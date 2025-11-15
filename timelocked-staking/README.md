# TechGov Token - Governance Token with Staking and Delegation

A SIP-010 compliant fungible token smart contract featuring time-locked staking with voting power multipliers, flexible delegation mechanics, authorized minting capabilities, and comprehensive governance utilities for decentralized protocol management.

## Token Specifications

- **Name**: TechGov Token
- **Symbol**: TGOV
- **Decimals**: 6
- **Initial Supply**: 1,000,000,000,000,000 (1 quadrillion base units)
- **Metadata URI**: https://techgov.protocol/token-metadata.json

## Core Features

### SIP-010 Compliance
Implements the full SIP-010 fungible token standard with standard transfer, balance inquiry, and metadata functions.

### Time-Locked Staking System
Users can stake tokens with customizable lock periods to earn voting power multipliers:
- **Minimum Stake Duration**: 1,008 blocks (approximately 7 days)
- **Medium Stake Threshold**: 26,280 blocks (approximately 6 months)
  - Multiplier: 2x voting power
- **Long Stake Threshold**: 52,560 blocks (approximately 1 year)
  - Multiplier: 3x voting power

Staked tokens are locked until the duration expires and contribute enhanced voting power based on the multiplier.

### Delegation Mechanics
Token holders can delegate their voting power to other addresses while retaining token ownership. Delegation is flexible and can be revoked at any time.

### Voting Power Calculation
Total voting power for an address consists of:
1. Liquid token balance (1:1 ratio)
2. Staked tokens multiplied by time-based multiplier
3. Delegated voting power received from other addresses

### Authorization System
- **Deployer Controls**: Contract deployer has administrative privileges
- **Governance Contract Integration**: Optional governance contract can be configured with special privileges
- **Authorized Minters**: Deployer can grant and revoke minting authorization to specific addresses
- **Minting Toggle**: Minting can be enabled or disabled by deployer
- **Transfer Restrictions**: Transfers can be restricted by deployer for emergency situations

## Contract Functions

### Read-Only Functions

#### Token Information
```clarity
(get-name) → (response (string-ascii 32) uint)
(get-symbol) → (response (string-ascii 32) uint)
(get-decimals) → (response uint uint)
(get-token-uri) → (response (optional (string-utf8 256)) uint)
(get-total-supply) → (response uint uint)
```

#### Balance and Staking Queries
```clarity
(get-balance (principal)) → (response uint uint)
(get-staked-token-amount (principal)) → uint
(get-delegation-details (principal)) → (optional delegation-record)
```

#### Voting Power Calculations
```clarity
(calculate-base-voting-power (principal)) → uint
(calculate-total-voting-power (principal)) → uint
```
Base voting power includes liquid balance and staked tokens with multipliers. Total voting power additionally includes delegated power received.

### Public Functions

#### Initialization
```clarity
(initialize-token-distribution)
```
Mints initial supply to deployer. Can only be called once by deployer.

#### Token Operations
```clarity
(transfer (amount: uint) (sender: principal) (recipient: principal) (memo: optional buff 34))
```
Standard SIP-010 transfer function. Automatically updates voting power snapshots for both parties.

```clarity
(mint-tokens (amount: uint) (recipient: principal))
```
Mints new tokens to recipient. Requires minting authorization and active minting status.

```clarity
(burn-tokens (amount: uint))
```
Burns tokens from caller's balance, reducing total supply.

```clarity
(execute-batch-distribution (recipient-list: list 200 {recipient: principal, amount: uint}))
```
Distributes tokens to multiple recipients in a single transaction. Maximum 200 recipients per batch. Requires minting authorization.

#### Staking Operations
```clarity
(initiate-token-staking (amount: uint) (lock-duration-blocks: uint))
```
Stakes tokens with specified lock duration. Calculates and applies appropriate voting power multiplier. User cannot have existing stake.

```clarity
(withdraw-staked-tokens)
```
Withdraws staked tokens after lock period expires. Returns tokens to liquid balance.

#### Delegation Operations
```clarity
(assign-voting-delegation (delegate: principal) (amount: uint))
```
Delegates voting power to specified address. User cannot have existing delegation.

```clarity
(cancel-voting-delegation)
```
Revokes active delegation and returns voting power to delegator.

#### Administrative Functions
```clarity
(configure-governance-contract (governance-principal: principal))
```
Sets governance contract address. Deployer only.

```clarity
(grant-minting-authorization (minter-principal: principal))
```
Authorizes address to mint tokens. Deployer only.

```clarity
(revoke-minting-authorization (minter-principal: principal))
```
Removes minting authorization from address. Deployer only.

```clarity
(toggle-minting-capability)
```
Enables or disables minting globally. Deployer only.

```clarity
(toggle-transfer-restriction)
```
Enables or disables token transfers globally. Deployer only.

## Error Codes

- `u100` - ERR-UNAUTHORIZED: Caller lacks required authorization
- `u101` - ERR-CALLER-NOT-TOKEN-OWNER: Caller is not token owner
- `u102` - ERR-BALANCE-INSUFFICIENT: Insufficient token balance
- `u103` - ERR-AMOUNT-INVALID: Invalid amount specified
- `u104` - ERR-TRANSFER-EXECUTION-FAILED: Transfer operation failed
- `u105` - ERR-MINT-EXECUTION-FAILED: Mint operation failed
- `u106` - ERR-BURN-EXECUTION-FAILED: Burn operation failed
- `u107` - ERR-RECIPIENT-INVALID: Invalid recipient address
- `u108` - ERR-STAKE-LOCK-ACTIVE: Stake is still locked
- `u109` - ERR-STAKE-ALREADY-EXISTS: Active stake already exists
- `u110` - ERR-STAKE-NOT-FOUND: No stake record found
- `u111` - ERR-PRINCIPAL-INVALID: Invalid principal address