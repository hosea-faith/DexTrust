# DexTrust

A governance contract that tracks and aggregates the reliability of decentralized exchange operators, tokenizing trust through verifiable metrics.

## Overview

DexTrust is a Clarity smart contract deployed on the Stacks blockchain that creates a transparent, on-chain reputation system for DEX operators. The protocol tokenizes trust through the TRUST fungible token, which serves as both a reward mechanism and governance weight for participants.

The system tracks three core reliability metrics:
- **Trade Execution Rate**: Success rate of completed trades (40% weight)
- **Dispute Resolution Rate**: Percentage of disputes successfully resolved (30% weight)
- **Uptime Performance**: Operational availability based on validator reports (30% weight)

## Features

### Operator Registry
- Self-registration for DEX operators with automatic trust score initialization
- Operators start with a neutral score of 50 and receive 1 TRUST token upon registration
- Active/inactive status management with suspension capabilities
- Comprehensive on-chain metrics tracking

### Trust Scoring System
- Weighted aggregate scoring algorithm combining three reliability metrics
- Community-driven voting with stake-weighted influence
- Automatic suspension for operators falling below threshold score (25)
- Vote cooldown period of 144 blocks (~24 hours) to prevent manipulation

### TRUST Token Economics
- Fungible token representing tokenized reputation
- Earned through:
  - Operator registration: 1,000,000 micro-TRUST (1 TRUST)
  - Voting participation: 100,000 micro-TRUST (0.1 TRUST)
  - Metric reporting: 50,000 micro-TRUST (0.05 TRUST)
- 6 decimal precision (TRUST_MULTIPLIER = 1,000,000)

### Staking Mechanism
- Stake TRUST tokens for enhanced governance weight
- Staked tokens provide 2x voting power multiplier
- Configurable lock periods with enforced unlock heights
- Burns tokens from circulation during stake period

### Dispute Resolution
- File disputes against operators affecting their trust score
- Resolve disputes to improve operator standing
- Automatic score recalculation upon dispute actions

## Technical Specifications

| Specification | Value |
|---------------|-------|
| Blockchain | Stacks |
| Language | Clarity |
| Token Standard | SIP-010 Fungible Token |
| Contract Version | 1.0.0 |
| Maximum Score | 100 |
| Minimum Score | 0 |
| Suspension Threshold | 25 |
| Vote Cooldown | 144 blocks (~24 hours) |
| Initial Trust Reward | 1,000,000 (1 TRUST) |

### Data Structures

**Operator Registry**
```clarity
{
  name: (string-ascii 64),
  registered-at: uint,
  total-trades: uint,
  successful-trades: uint,
  disputes-filed: uint,
  disputes-resolved: uint,
  uptime-reports: uint,
  downtime-incidents: uint,
  aggregate-score: uint,
  vote-count: uint,
  is-active: bool,
  is-suspended: bool,
  last-updated: uint
}
```

**Staking Records**
```clarity
{
  staked-amount: uint,
  staked-at: uint,
  unlock-height: uint
}
```

## Installation

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) v1.0.0 or higher
- [Node.js](https://nodejs.org/) v16 or higher (for testing)

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-org/DexTrust.git
cd DexTrust
```

2. Install dependencies:
```bash
cd DexTrust_contract
npm install
```

3. Verify the contract compiles:
```bash
clarinet check
```

4. Run the test suite:
```bash
npm test
```

## Usage Examples

### Register as a DEX Operator

```clarity
;; Register with a display name
(contract-call? .DexTrust register-operator "MyDEX Exchange")
;; Returns: (ok true)
;; Side effects: Operator registered, 1 TRUST minted to caller
```

### Vote on Operator Trust Score

```clarity
;; Submit a trust score vote (0-100) for an operator
(contract-call? .DexTrust vote-trust-score 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 u85)
;; Returns: (ok <new-weighted-score>)
;; Requires: Caller is not the operator, cooldown period elapsed
```

### Report Metrics

```clarity
;; Validators report operator performance metrics
(contract-call? .DexTrust report-metrics
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7
  u98  ;; trade-success-rate (0-100)
  u99  ;; uptime-percentage (0-100)
  u100 ;; dispute-resolution-rate (0-100)
)
;; Returns: (ok <new-score>)
```

### Record Trade Execution

```clarity
;; Record a successful trade
(contract-call? .DexTrust record-trade 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 true)

;; Record a failed trade
(contract-call? .DexTrust record-trade 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 false)
```

### Stake TRUST Tokens

```clarity
;; Stake 1000 TRUST tokens for 1000 blocks
(contract-call? .DexTrust stake-trust u1000000000 u1000)
;; Returns: (ok true)

;; Unstake after lock period expires
(contract-call? .DexTrust unstake-trust)
;; Returns: (ok <staked-amount>)
```

### Query Operator Information

```clarity
;; Get full operator details
(contract-call? .DexTrust get-operator 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)

;; Get trust score only
(contract-call? .DexTrust get-trust-score 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
;; Returns: (ok u85)

;; Get operator performance metrics
(contract-call? .DexTrust get-operator-metrics 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
;; Returns: (ok { score: u85, total-trades: u1000, success-rate: u98, ... })
```

## Contract Functions Documentation

### Public Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `register-operator` | `name: (string-ascii 64)` | Register caller as a DEX operator |
| `vote-trust-score` | `operator: principal, score: uint` | Submit trust score vote (0-100) |
| `report-metrics` | `operator: principal, trade-success-rate: uint, uptime-percentage: uint, dispute-resolution-rate: uint` | Submit performance metrics |
| `record-trade` | `operator: principal, successful: bool` | Record trade execution result |
| `file-dispute` | `operator: principal` | File dispute against operator |
| `resolve-dispute` | `operator: principal` | Mark dispute as resolved |
| `stake-trust` | `amount: uint, lock-blocks: uint` | Stake TRUST tokens |
| `unstake-trust` | None | Withdraw staked tokens after lock period |
| `transfer-trust` | `amount: uint, recipient: principal` | Transfer TRUST tokens |
| `deactivate-operator` | `operator: principal` | Deactivate operator (self or owner) |
| `reactivate-operator` | `operator: principal` | Reactivate suspended operator (owner only) |

### Read-Only Functions

| Function | Parameters | Returns |
|----------|------------|---------|
| `get-operator` | `operator: principal` | Optional operator data tuple |
| `get-trust-score` | `operator: principal` | Response with score or error |
| `get-total-operators` | None | Total registered operator count |
| `get-trust-balance` | `account: principal` | TRUST token balance |
| `get-total-trust-supply` | None | Total minted TRUST tokens |
| `get-voter-record` | `voter: principal, operator: principal` | Voting history for pair |
| `get-stake-info` | `staker: principal` | Staking record details |
| `get-trust-metadata` | `account: principal` | Account reputation metadata |
| `can-vote` | `voter: principal, operator: principal` | Boolean voting eligibility |
| `get-voting-power` | `account: principal` | Calculated vote weight |
| `is-operator-suspended` | `operator: principal` | Suspension status |
| `get-operator-metrics` | `operator: principal` | Aggregated performance metrics |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | `ERR-NOT-AUTHORIZED` | Caller lacks required permissions |
| u101 | `ERR-OPERATOR-EXISTS` | Operator already registered |
| u102 | `ERR-OPERATOR-NOT-FOUND` | Operator not in registry |
| u103 | `ERR-INVALID-SCORE` | Score outside valid range (0-100) |
| u104 | `ERR-ALREADY-VOTED` | Vote already recorded |
| u105 | `ERR-INVALID-AMOUNT` | Invalid token amount |
| u106 | `ERR-INSUFFICIENT-TRUST` | Insufficient TRUST balance |
| u107 | `ERR-COOLDOWN-ACTIVE` | Cooldown period not elapsed |
| u108 | `ERR-OPERATOR-SUSPENDED` | Operator is suspended |
| u109 | `ERR-SELF-VOTE` | Cannot vote for self |

## Deployment Guide

### Local Development

1. Start the Clarinet console:
```bash
cd DexTrust_contract
clarinet console
```

2. Deploy and interact with the contract in the REPL environment.

### Testnet Deployment

1. Configure your deployment wallet in `settings/Devnet.toml` or `settings/Testnet.toml`

2. Generate deployment plan:
```bash
clarinet deployments generate --testnet
```

3. Apply the deployment:
```bash
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Ensure thorough testing on testnet
2. Configure mainnet settings in `settings/Mainnet.toml`
3. Generate and review deployment plan:
```bash
clarinet deployments generate --mainnet
```
4. Apply with appropriate security measures:
```bash
clarinet deployments apply --mainnet
```

## Security Notes

### Access Control
- The `CONTRACT-OWNER` is set to the deployer address (`tx-sender` at deployment)
- Only the contract owner can call `reactivate-operator`
- Operators can deactivate themselves; the owner can deactivate any operator

### Anti-Gaming Measures
- **Self-voting prevention**: Users cannot vote for their own operator account
- **Vote cooldown**: 144-block (~24 hour) cooldown between votes on the same operator
- **Stake-weighted voting**: Higher stake provides proportionally more influence
- **Suspension threshold**: Operators falling below score of 25 are automatically suspended

### Token Security
- TRUST tokens are burned during staking to prevent double-counting
- Tokens are re-minted upon successful unstake after lock period
- Standard SIP-010 transfer functionality with amount validation

### Known Considerations
- Metric reporters are not permissioned; consider implementing a validator whitelist for production
- Trade recording is open; integrate with actual DEX contracts for authentic data
- Score calculations use integer division which may cause minor precision loss
- The contract owner has significant privileges; consider implementing multisig governance

### Audit Recommendations
- Conduct formal verification of the scoring algorithm
- Implement rate limiting on metric reports
- Add events/prints for off-chain indexing
- Consider time-weighted score decay for inactive operators

## Project Structure

```
DexTrust/
├── README.md
├── .gitignore
└── DexTrust_contract/
    ├── Clarinet.toml
    ├── contracts/
    │   └── DexTrust.clar
    ├── tests/
    ├── settings/
    ├── package.json
    ├── tsconfig.json
    └── vitest.config.js
```

## License

This project is open source. See the LICENSE file for details.

## Contributing

Contributions are welcome. Please ensure all changes pass the test suite and follow Clarity best practices.

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Run tests: `npm test`
5. Submit a pull request
