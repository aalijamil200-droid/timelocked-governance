;; Governance Token with Staking and Delegation System
;; A SIP-010 compliant fungible token featuring time-locked staking with voting power multipliers,
;; flexible delegation mechanics, authorized minting capabilities, and comprehensive governance utilities
;; for decentralized protocol management and community-driven decision making.

(define-trait sip-010-trait
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-name () (response (string-ascii 32) uint))
    (get-symbol () (response (string-ascii 32) uint))
    (get-decimals () (response uint uint))
    (get-balance (principal) (response uint uint))
    (get-total-supply () (response uint uint))
    (get-token-uri () (response (optional (string-utf8 256)) uint))
  )
)

(define-constant contract-deployer tx-sender)
(define-constant ERR-UNAUTHORIZED u100)
(define-constant ERR-CALLER-NOT-TOKEN-OWNER u101)
(define-constant ERR-BALANCE-INSUFFICIENT u102)
(define-constant ERR-AMOUNT-INVALID u103)
(define-constant ERR-TRANSFER-EXECUTION-FAILED u104)
(define-constant ERR-MINT-EXECUTION-FAILED u105)
(define-constant ERR-BURN-EXECUTION-FAILED u106)
(define-constant ERR-RECIPIENT-INVALID u107)
(define-constant ERR-STAKE-LOCK-ACTIVE u108)
(define-constant ERR-STAKE-ALREADY-EXISTS u109)
(define-constant ERR-STAKE-NOT-FOUND u110)
(define-constant ERR-PRINCIPAL-INVALID u111)

(define-constant token-name "TechGov Token")
(define-constant token-symbol "TGOV")
(define-constant token-decimals u6)
(define-constant token-metadata-uri u"https://techgov.protocol/token-metadata.json")
(define-constant initial-token-supply u1000000000000000)
(define-constant minimum-stake-duration u1008)
(define-constant medium-stake-threshold u26280)
(define-constant long-stake-threshold u52560)
(define-constant base-voting-multiplier u1)
(define-constant medium-stake-multiplier u2)
(define-constant long-stake-multiplier u3)
(define-constant max-batch-recipients u200)

(define-data-var circulating-token-supply uint initial-token-supply)
(define-data-var protocol-governance-contract (optional principal) none)
(define-data-var token-minting-active bool true)
(define-data-var token-transfers-restricted bool false)

(define-map account-token-balances principal uint)
(define-map account-token-allowances { owner: principal, spender: principal } uint)

(define-map account-staking-records
  { account-holder: principal }
  { 
    staked-token-amount: uint, 
    staking-initiation-block: uint, 
    stake-duration-blocks: uint,
    voting-power-multiplier: uint
  }
)

(define-map account-delegation-records
  { delegating-account: principal }
  { 
    receiving-delegate: principal, 
    delegated-token-amount: uint, 
    delegation-initiation-block: uint 
  }
)

(define-map account-voting-power-snapshot
  { governance-participant: principal }
  { 
    total-voting-power: uint, 
    snapshot-block-height: uint 
  }
)

(define-map protocol-authorized-minters
  { minting-account: principal }
  { minter-status-active: bool, minter-authorization-block: uint }
)

(define-read-only (get-name)
  (ok token-name)
)

(define-read-only (get-symbol)
  (ok token-symbol)
)

(define-read-only (get-decimals)
  (ok token-decimals)
)

(define-read-only (get-balance (account-principal principal))
  (ok (default-to u0 (map-get? account-token-balances account-principal)))
)

(define-read-only (get-total-supply)
  (ok (var-get circulating-token-supply))
)

(define-read-only (get-token-uri)
  (ok (some token-metadata-uri))
)

(define-read-only (get-staked-token-amount (staking-account principal))
  (match (map-get? account-staking-records { account-holder: staking-account })
    staking-record (get staked-token-amount staking-record)
    u0
  )
)

(define-read-only (get-delegation-details (delegating-account principal))
  (map-get? account-delegation-records { delegating-account: delegating-account })
)

(define-read-only (calculate-base-voting-power (governance-account principal))
  (let
    (
      (liquid-token-balance (unwrap-panic (get-balance governance-account)))
      (staking-record-data (map-get? account-staking-records { account-holder: governance-account }))
      (staking-enhanced-power (match staking-record-data
        stake-data (* (get staked-token-amount stake-data) (get voting-power-multiplier stake-data))
        u0))
    )
    (+ liquid-token-balance staking-enhanced-power)
  )
)

(define-read-only (calculate-total-voting-power (governance-account principal))
  (let
    (
      (base-account-power (calculate-base-voting-power governance-account))
      (delegation-record-data (map-get? account-delegation-records { delegating-account: governance-account }))
    )
    (match delegation-record-data
      delegation-data (if (is-eq (get receiving-delegate delegation-data) governance-account)
             (+ base-account-power (get delegated-token-amount delegation-data))
             base-account-power)
      base-account-power)
  )
)

(define-private (verify-minting-authorization (requesting-caller principal))
  (or (is-eq requesting-caller contract-deployer)
      (match (var-get protocol-governance-contract)
        governance-contract-principal (is-eq requesting-caller governance-contract-principal)
        false)
      (default-to false 
        (get minter-status-active 
          (map-get? protocol-authorized-minters { minting-account: requesting-caller }))))
)

(define-private (refresh-voting-power-snapshot (governance-account principal))
  (let
    (
      (updated-voting-power (calculate-total-voting-power governance-account))
    )
    (map-set account-voting-power-snapshot
      { governance-participant: governance-account }
      { total-voting-power: updated-voting-power, snapshot-block-height: stacks-block-height })
    (ok updated-voting-power)
  )
)

(define-private (calculate-staking-multiplier (stake-duration-blocks uint))
  (if (>= stake-duration-blocks long-stake-threshold)
    long-stake-multiplier
    (if (>= stake-duration-blocks medium-stake-threshold)
      medium-stake-multiplier
      base-voting-multiplier))
)

(define-private (execute-single-batch-transfer 
  (recipient-transfer-data { recipient: principal, amount: uint })
  (accumulated-result (response bool uint)))
  (match accumulated-result
    transfer-success (transfer (get amount recipient-transfer-data) tx-sender (get recipient recipient-transfer-data) none)
    transfer-error (err transfer-error)
  )
)

(define-public (transfer (transfer-amount uint) (sending-account principal) (receiving-account principal) (transfer-memo (optional (buff 34))))
  (begin
    (asserts! (or (is-eq tx-sender sending-account) (is-eq contract-caller sending-account)) (err ERR-CALLER-NOT-TOKEN-OWNER))
    (asserts! (> transfer-amount u0) (err ERR-AMOUNT-INVALID))
    (asserts! (not (is-eq sending-account receiving-account)) (err ERR-RECIPIENT-INVALID))
    (asserts! (not (var-get token-transfers-restricted)) (err ERR-UNAUTHORIZED))
    
    (let
      (
        (sender-current-balance (unwrap! (get-balance sending-account) (err ERR-BALANCE-INSUFFICIENT)))
        (recipient-current-balance (unwrap! (get-balance receiving-account) (err ERR-BALANCE-INSUFFICIENT)))
      )
      (asserts! (>= sender-current-balance transfer-amount) (err ERR-BALANCE-INSUFFICIENT))
      
      (map-set account-token-balances sending-account (- sender-current-balance transfer-amount))
      (map-set account-token-balances receiving-account (+ recipient-current-balance transfer-amount))
      
      (unwrap! (refresh-voting-power-snapshot sending-account) (err ERR-TRANSFER-EXECUTION-FAILED))
      (unwrap! (refresh-voting-power-snapshot receiving-account) (err ERR-BURN-EXECUTION-FAILED))
      
      (print { 
        event: "transfer", 
        from: sending-account, 
        to: receiving-account, 
        amount: transfer-amount, 
        memo: transfer-memo 
      })
      (ok true)
    )
  )
)

(define-public (initialize-token-distribution)
  (begin
    (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED))
    (map-set account-token-balances contract-deployer initial-token-supply)
    (unwrap! (refresh-voting-power-snapshot contract-deployer) (err ERR-BALANCE-INSUFFICIENT))
    (print { event: "token-initialized", total-supply: initial-token-supply })
    (ok true)
  )
)

(define-public (configure-governance-contract (governance-contract-principal principal))
  (begin
    (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED))
    (asserts! (is-standard governance-contract-principal) (err ERR-PRINCIPAL-INVALID))
    (var-set protocol-governance-contract (some governance-contract-principal))
    (print { event: "governance-contract-set", contract: governance-contract-principal })
    (ok true)
  )
)

(define-public (mint-tokens (minting-amount uint) (recipient-account principal))
  (begin
    (asserts! (verify-minting-authorization tx-sender) (err ERR-UNAUTHORIZED))
    (asserts! (var-get token-minting-active) (err ERR-MINT-EXECUTION-FAILED))
    (asserts! (> minting-amount u0) (err ERR-AMOUNT-INVALID))
    (asserts! (is-standard recipient-account) (err ERR-PRINCIPAL-INVALID))
    
    (let
      (
        (recipient-existing-balance (unwrap! (get-balance recipient-account) (err ERR-MINT-EXECUTION-FAILED)))
        (updated-total-supply (+ (var-get circulating-token-supply) minting-amount))
      )
      (map-set account-token-balances recipient-account (+ recipient-existing-balance minting-amount))
      (var-set circulating-token-supply updated-total-supply)
      (unwrap! (refresh-voting-power-snapshot recipient-account) (err ERR-MINT-EXECUTION-FAILED))
      
      (print { event: "mint", recipient: recipient-account, amount: minting-amount })
      (ok true)
    )
  )
)

(define-public (burn-tokens (burning-amount uint))
  (let
    (
      (burner-current-balance (unwrap! (get-balance tx-sender) (err ERR-BURN-EXECUTION-FAILED)))
      (reduced-total-supply (- (var-get circulating-token-supply) burning-amount))
    )
    (asserts! (>= burner-current-balance burning-amount) (err ERR-BALANCE-INSUFFICIENT))
    (asserts! (> burning-amount u0) (err ERR-AMOUNT-INVALID))
    
    (map-set account-token-balances tx-sender (- burner-current-balance burning-amount))
    (var-set circulating-token-supply reduced-total-supply)
    (unwrap! (refresh-voting-power-snapshot tx-sender) (err ERR-AMOUNT-INVALID))
    
    (print { event: "burn", burner: tx-sender, amount: burning-amount })
    (ok true)
  )
)

(define-public (initiate-token-staking (staking-amount uint) (lock-duration-blocks uint))
  (let
    (
      (staker-liquid-balance (unwrap! (get-balance tx-sender) (err ERR-BALANCE-INSUFFICIENT)))
      (existing-staking-record (map-get? account-staking-records { account-holder: tx-sender }))
      (calculated-multiplier (calculate-staking-multiplier lock-duration-blocks))
    )
    (asserts! (is-none existing-staking-record) (err ERR-STAKE-ALREADY-EXISTS))
    (asserts! (>= staker-liquid-balance staking-amount) (err ERR-BALANCE-INSUFFICIENT))
    (asserts! (> staking-amount u0) (err ERR-AMOUNT-INVALID))
    (asserts! (>= lock-duration-blocks minimum-stake-duration) (err ERR-AMOUNT-INVALID))
    
    (map-set account-token-balances tx-sender (- staker-liquid-balance staking-amount))
    
    (map-set account-staking-records
      { account-holder: tx-sender }
      {
        staked-token-amount: staking-amount,
        staking-initiation-block: stacks-block-height,
        stake-duration-blocks: lock-duration-blocks,
        voting-power-multiplier: calculated-multiplier
      })
    
    (unwrap! (refresh-voting-power-snapshot tx-sender) (err ERR-BALANCE-INSUFFICIENT))
    (print { event: "tokens-staked", staker: tx-sender, amount: staking-amount, lock-period: lock-duration-blocks })
    (ok true)
  )
)

(define-public (withdraw-staked-tokens)
  (let
    (
      (staking-record-data (unwrap! (map-get? account-staking-records { account-holder: tx-sender }) (err ERR-STAKE-NOT-FOUND)))
      (unstaker-liquid-balance (unwrap! (get-balance tx-sender) (err ERR-BALANCE-INSUFFICIENT)))
      (staked-amount (get staked-token-amount staking-record-data))
      (unlock-target-block (+ (get staking-initiation-block staking-record-data) (get stake-duration-blocks staking-record-data)))
    )
    (asserts! (>= stacks-block-height unlock-target-block) (err ERR-STAKE-LOCK-ACTIVE))
    
    (map-set account-token-balances tx-sender (+ unstaker-liquid-balance staked-amount))
    (map-delete account-staking-records { account-holder: tx-sender })
    
    (unwrap! (refresh-voting-power-snapshot tx-sender) (err ERR-AMOUNT-INVALID))
    (print { event: "tokens-unstaked", staker: tx-sender, amount: staked-amount })
    (ok true)
  )
)

(define-public (assign-voting-delegation (delegate-recipient principal) (delegation-amount uint))
  (let
    (
      (delegator-liquid-balance (unwrap! (get-balance tx-sender) (err ERR-BALANCE-INSUFFICIENT)))
      (existing-delegation-record (map-get? account-delegation-records { delegating-account: tx-sender }))
    )
    (asserts! (is-none existing-delegation-record) (err ERR-STAKE-ALREADY-EXISTS))
    (asserts! (>= delegator-liquid-balance delegation-amount) (err ERR-BALANCE-INSUFFICIENT))
    (asserts! (> delegation-amount u0) (err ERR-AMOUNT-INVALID))
    (asserts! (not (is-eq tx-sender delegate-recipient)) (err ERR-RECIPIENT-INVALID))
    
    (map-set account-delegation-records
      { delegating-account: tx-sender }
      {
        receiving-delegate: delegate-recipient,
        delegated-token-amount: delegation-amount,
        delegation-initiation-block: stacks-block-height
      })
    
    (unwrap! (refresh-voting-power-snapshot tx-sender) (err ERR-STAKE-NOT-FOUND))
    (unwrap! (refresh-voting-power-snapshot delegate-recipient) (err ERR-BALANCE-INSUFFICIENT))
    
    (print { event: "voting-power-delegated", delegator: tx-sender, delegate: delegate-recipient, amount: delegation-amount })
    (ok true)
  )
)

(define-public (cancel-voting-delegation)
  (let
    (
      (delegation-record-data (unwrap! (map-get? account-delegation-records { delegating-account: tx-sender }) (err ERR-STAKE-NOT-FOUND)))
      (delegate-principal (get receiving-delegate delegation-record-data))
    )
    (map-delete account-delegation-records { delegating-account: tx-sender })
    
    (unwrap! (refresh-voting-power-snapshot tx-sender) (err ERR-AMOUNT-INVALID))
    (unwrap! (refresh-voting-power-snapshot delegate-principal) (err ERR-RECIPIENT-INVALID))
    
    (print { event: "delegation-revoked", delegator: tx-sender, delegate: delegate-principal })
    (ok true)
  )
)

(define-public (grant-minting-authorization (authorized-minter-principal principal))
  (begin
    (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED))
    (asserts! (is-standard authorized-minter-principal) (err ERR-PRINCIPAL-INVALID))
    (map-set protocol-authorized-minters
      { minting-account: authorized-minter-principal }
      { minter-status-active: true, minter-authorization-block: stacks-block-height })
    (print { event: "minter-authorized", minter: authorized-minter-principal })
    (ok true)
  )
)

(define-public (revoke-minting-authorization (minter-principal principal))
  (begin
    (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED))
    (asserts! (is-standard minter-principal) (err ERR-PRINCIPAL-INVALID))
    (map-delete protocol-authorized-minters { minting-account: minter-principal })
    (print { event: "minter-revoked", minter: minter-principal })
    (ok true)
  )
)

(define-public (toggle-minting-capability)
  (begin
    (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED))
    (var-set token-minting-active (not (var-get token-minting-active)))
    (print { event: "minting-toggled", enabled: (var-get token-minting-active) })
    (ok true)
  )
)

(define-public (toggle-transfer-restriction)
  (begin
    (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED))
    (var-set token-transfers-restricted (not (var-get token-transfers-restricted)))
    (print { event: "transfer-restrictions-toggled", enabled: (var-get token-transfers-restricted) })
    (ok true)
  )
)

(define-public (execute-batch-distribution (recipient-list (list 200 { recipient: principal, amount: uint })))
  (begin
    (asserts! (verify-minting-authorization tx-sender) (err ERR-UNAUTHORIZED))
    (fold execute-single-batch-transfer recipient-list (ok true))
  )
)