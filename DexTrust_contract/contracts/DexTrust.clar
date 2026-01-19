;; title: DexTrust
;; version: 1.0.0
;; summary: A governance contract for tracking DEX operator reliability
;; description: Tracks and aggregates the reliability of decentralized exchange operators,
;;              tokenizing trust through verifiable metrics including trade execution,
;;              uptime, and dispute resolution.

;; =====================
;; TRAITS
;; =====================

;; =====================
;; TOKEN DEFINITIONS
;; =====================

;; TRUST token - represents tokenized trust score
(define-fungible-token TRUST)

;; =====================
;; CONSTANTS
;; =====================

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-OPERATOR-EXISTS (err u101))
(define-constant ERR-OPERATOR-NOT-FOUND (err u102))
(define-constant ERR-INVALID-SCORE (err u103))
(define-constant ERR-ALREADY-VOTED (err u104))
(define-constant ERR-INVALID-AMOUNT (err u105))
(define-constant ERR-INSUFFICIENT-TRUST (err u106))
(define-constant ERR-COOLDOWN-ACTIVE (err u107))
(define-constant ERR-OPERATOR-SUSPENDED (err u108))
(define-constant ERR-SELF-VOTE (err u109))

;; Scoring parameters
(define-constant MAX-SCORE u100)
(define-constant MIN-SCORE u0)
(define-constant TRUST-MULTIPLIER u1000000) ;; 6 decimal precision
(define-constant VOTE-COOLDOWN-BLOCKS u144) ;; ~24 hours at 10 min blocks
(define-constant SUSPENSION-THRESHOLD u25) ;; Score below this = suspended
(define-constant INITIAL-TRUST-REWARD u1000000) ;; 1 TRUST token for registration

;; =====================
;; DATA VARS
;; =====================

;; Total registered operators
(define-data-var total-operators uint u0)

;; Total trust tokens minted
(define-data-var total-trust-minted uint u0)

;; Governance parameters
(define-data-var min-votes-for-score-update uint u3)
(define-data-var trust-decay-rate uint u1) ;; Decay per epoch (percentage)

;; =====================
;; DATA MAPS
;; =====================

;; DEX Operator registry
(define-map operators
  principal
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
)

;; Voter records - tracks who voted for which operator
(define-map voter-records
  { voter: principal, operator: principal }
  {
    last-vote-block: uint,
    vote-score: uint,
    vote-weight: uint
  }
)

;; Trust token balances metadata (additional to ft balance)
(define-map trust-metadata
  principal
  {
    earned-from-voting: uint,
    earned-from-reporting: uint,
    staked-amount: uint,
    reputation-level: uint
  }
)

;; Staking records for governance weight
(define-map staking-records
  principal
  {
    staked-amount: uint,
    staked-at: uint,
    unlock-height: uint
  }
)

;; Metric reports submitted by validators
(define-map metric-reports
  { operator: principal, reporter: principal, block-height: uint }
  {
    trade-success-rate: uint,
    uptime-percentage: uint,
    dispute-resolution-rate: uint,
    timestamp: uint
  }
)

;; =====================
;; PRIVATE FUNCTIONS
;; =====================

;; Calculate weighted trust score
(define-private (calculate-trust-score
  (successful-trades uint)
  (total-trades uint)
  (disputes-resolved uint)
  (disputes-filed uint)
  (uptime-reports uint)
  (downtime-incidents uint))
  (let
    (
      ;; Trade execution score (40% weight)
      (trade-score (if (> total-trades u0)
        (* (/ (* successful-trades u100) total-trades) u40)
        u40))
      ;; Dispute resolution score (30% weight)
      (dispute-score (if (> disputes-filed u0)
        (* (/ (* disputes-resolved u100) disputes-filed) u30)
        u30))
      ;; Uptime score (30% weight)
      (uptime-score (if (> (+ uptime-reports downtime-incidents) u0)
        (* (/ (* uptime-reports u100) (+ uptime-reports downtime-incidents)) u30)
        u30))
    )
    (/ (+ (+ trade-score dispute-score) uptime-score) u100)
  )
)

;; Calculate vote weight based on staked TRUST
(define-private (get-vote-weight (voter principal))
  (let
    (
      (trust-balance (ft-get-balance TRUST voter))
      (stake-data (default-to
        { staked-amount: u0, staked-at: u0, unlock-height: u0 }
        (map-get? staking-records voter)))
    )
    ;; Weight = balance + (2 * staked amount)
    (+ trust-balance (* (get staked-amount stake-data) u2))
  )
)

;; Check if operator is valid and active
(define-private (is-valid-operator (operator principal))
  (match (map-get? operators operator)
    op-data (and (get is-active op-data) (not (get is-suspended op-data)))
    false
  )
)

;; =====================
;; PUBLIC FUNCTIONS
;; =====================

;; Register a new DEX operator
(define-public (register-operator (name (string-ascii 64)))
  (let
    (
      (operator tx-sender)
      (current-block stacks-block-height)
    )
    ;; Check if operator already exists
    (asserts! (is-none (map-get? operators operator)) ERR-OPERATOR-EXISTS)

    ;; Register the operator
    (map-set operators operator {
      name: name,
      registered-at: current-block,
      total-trades: u0,
      successful-trades: u0,
      disputes-filed: u0,
      disputes-resolved: u0,
      uptime-reports: u0,
      downtime-incidents: u0,
      aggregate-score: u50, ;; Start at neutral score
      vote-count: u0,
      is-active: true,
      is-suspended: false,
      last-updated: current-block
    })

    ;; Initialize trust metadata for operator
    (map-set trust-metadata operator {
      earned-from-voting: u0,
      earned-from-reporting: u0,
      staked-amount: u0,
      reputation-level: u1
    })

    ;; Increment operator count
    (var-set total-operators (+ (var-get total-operators) u1))

    ;; Mint initial TRUST tokens as registration reward
    (try! (ft-mint? TRUST INITIAL-TRUST-REWARD operator))
    (var-set total-trust-minted (+ (var-get total-trust-minted) INITIAL-TRUST-REWARD))

    (ok true)
  )
)

;; Submit a trust score vote for an operator
(define-public (vote-trust-score (operator principal) (score uint))
  (let
    (
      (voter tx-sender)
      (current-block stacks-block-height)
      (vote-weight (get-vote-weight voter))
      (existing-vote (map-get? voter-records { voter: voter, operator: operator }))
    )
    ;; Validate inputs
    (asserts! (not (is-eq voter operator)) ERR-SELF-VOTE)
    (asserts! (<= score MAX-SCORE) ERR-INVALID-SCORE)
    (asserts! (is-valid-operator operator) ERR-OPERATOR-NOT-FOUND)

    ;; Check cooldown period
    (asserts!
      (match existing-vote
        vote-data (> current-block (+ (get last-vote-block vote-data) VOTE-COOLDOWN-BLOCKS))
        true
      )
      ERR-COOLDOWN-ACTIVE
    )

    ;; Record the vote
    (map-set voter-records
      { voter: voter, operator: operator }
      {
        last-vote-block: current-block,
        vote-score: score,
        vote-weight: vote-weight
      }
    )

    ;; Update operator's aggregate score
    (match (map-get? operators operator)
      op-data
      (let
        (
          (current-score (get aggregate-score op-data))
          (current-vote-count (get vote-count op-data))
          (new-vote-count (+ current-vote-count u1))
          ;; Weighted average: ((current * count) + (new * weight)) / (count + weight)
          (weighted-score (/
            (+ (* current-score current-vote-count) (* score vote-weight))
            (+ current-vote-count vote-weight)
          ))
          (is-now-suspended (< weighted-score SUSPENSION-THRESHOLD))
        )
        (map-set operators operator (merge op-data {
          aggregate-score: weighted-score,
          vote-count: new-vote-count,
          is-suspended: is-now-suspended,
          last-updated: current-block
        }))

        ;; Reward voter with TRUST tokens
        (try! (ft-mint? TRUST (/ INITIAL-TRUST-REWARD u10) voter))
        (var-set total-trust-minted (+ (var-get total-trust-minted) (/ INITIAL-TRUST-REWARD u10)))

        (ok weighted-score)
      )
      ERR-OPERATOR-NOT-FOUND
    )
  )
)

;; Report metrics for an operator (validators/reporters)
(define-public (report-metrics
  (operator principal)
  (trade-success-rate uint)
  (uptime-percentage uint)
  (dispute-resolution-rate uint))
  (let
    (
      (reporter tx-sender)
      (current-block stacks-block-height)
    )
    ;; Validate inputs
    (asserts! (is-valid-operator operator) ERR-OPERATOR-NOT-FOUND)
    (asserts! (<= trade-success-rate u100) ERR-INVALID-SCORE)
    (asserts! (<= uptime-percentage u100) ERR-INVALID-SCORE)
    (asserts! (<= dispute-resolution-rate u100) ERR-INVALID-SCORE)

    ;; Store the metric report
    (map-set metric-reports
      { operator: operator, reporter: reporter, block-height: current-block }
      {
        trade-success-rate: trade-success-rate,
        uptime-percentage: uptime-percentage,
        dispute-resolution-rate: dispute-resolution-rate,
        timestamp: current-block
      }
    )

    ;; Update operator metrics based on report
    (match (map-get? operators operator)
      op-data
      (let
        (
          (new-uptime (if (>= uptime-percentage u95)
            (+ (get uptime-reports op-data) u1)
            (get uptime-reports op-data)))
          (new-downtime (if (< uptime-percentage u95)
            (+ (get downtime-incidents op-data) u1)
            (get downtime-incidents op-data)))
          (new-score (calculate-trust-score
            (get successful-trades op-data)
            (get total-trades op-data)
            (get disputes-resolved op-data)
            (get disputes-filed op-data)
            new-uptime
            new-downtime))
        )
        (map-set operators operator (merge op-data {
          uptime-reports: new-uptime,
          downtime-incidents: new-downtime,
          aggregate-score: new-score,
          last-updated: current-block
        }))

        ;; Reward reporter
        (try! (ft-mint? TRUST (/ INITIAL-TRUST-REWARD u20) reporter))

        (ok new-score)
      )
      ERR-OPERATOR-NOT-FOUND
    )
  )
)

;; Record trade execution (called by operator or authorized reporter)
(define-public (record-trade (operator principal) (successful bool))
  (let
    (
      (current-block stacks-block-height)
    )
    (asserts! (is-valid-operator operator) ERR-OPERATOR-NOT-FOUND)

    (match (map-get? operators operator)
      op-data
      (let
        (
          (new-total (+ (get total-trades op-data) u1))
          (new-successful (if successful
            (+ (get successful-trades op-data) u1)
            (get successful-trades op-data)))
          (new-score (calculate-trust-score
            new-successful
            new-total
            (get disputes-resolved op-data)
            (get disputes-filed op-data)
            (get uptime-reports op-data)
            (get downtime-incidents op-data)))
        )
        (map-set operators operator (merge op-data {
          total-trades: new-total,
          successful-trades: new-successful,
          aggregate-score: new-score,
          last-updated: current-block
        }))
        (ok new-score)
      )
      ERR-OPERATOR-NOT-FOUND
    )
  )
)

;; File a dispute against an operator
(define-public (file-dispute (operator principal))
  (let
    (
      (current-block stacks-block-height)
    )
    (asserts! (is-valid-operator operator) ERR-OPERATOR-NOT-FOUND)

    (match (map-get? operators operator)
      op-data
      (let
        (
          (new-disputes (+ (get disputes-filed op-data) u1))
          (new-score (calculate-trust-score
            (get successful-trades op-data)
            (get total-trades op-data)
            (get disputes-resolved op-data)
            new-disputes
            (get uptime-reports op-data)
            (get downtime-incidents op-data)))
          (is-now-suspended (< new-score SUSPENSION-THRESHOLD))
        )
        (map-set operators operator (merge op-data {
          disputes-filed: new-disputes,
          aggregate-score: new-score,
          is-suspended: is-now-suspended,
          last-updated: current-block
        }))
        (ok new-score)
      )
      ERR-OPERATOR-NOT-FOUND
    )
  )
)

;; Resolve a dispute (governance action)
(define-public (resolve-dispute (operator principal))
  (let
    (
      (current-block stacks-block-height)
    )
    (asserts! (is-some (map-get? operators operator)) ERR-OPERATOR-NOT-FOUND)

    (match (map-get? operators operator)
      op-data
      (let
        (
          (new-resolved (+ (get disputes-resolved op-data) u1))
          (new-score (calculate-trust-score
            (get successful-trades op-data)
            (get total-trades op-data)
            new-resolved
            (get disputes-filed op-data)
            (get uptime-reports op-data)
            (get downtime-incidents op-data)))
        )
        (map-set operators operator (merge op-data {
          disputes-resolved: new-resolved,
          aggregate-score: new-score,
          last-updated: current-block
        }))
        (ok new-score)
      )
      ERR-OPERATOR-NOT-FOUND
    )
  )
)

;; Stake TRUST tokens for governance weight
(define-public (stake-trust (amount uint) (lock-blocks uint))
  (let
    (
      (staker tx-sender)
      (current-block stacks-block-height)
      (balance (ft-get-balance TRUST staker))
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= balance amount) ERR-INSUFFICIENT-TRUST)

    ;; Transfer to contract (burn from circulation)
    (try! (ft-burn? TRUST amount staker))

    ;; Record stake
    (map-set staking-records staker {
      staked-amount: amount,
      staked-at: current-block,
      unlock-height: (+ current-block lock-blocks)
    })

    ;; Update metadata
    (match (map-get? trust-metadata staker)
      meta
      (map-set trust-metadata staker (merge meta {
        staked-amount: (+ (get staked-amount meta) amount)
      }))
      (map-set trust-metadata staker {
        earned-from-voting: u0,
        earned-from-reporting: u0,
        staked-amount: amount,
        reputation-level: u1
      })
    )

    (ok true)
  )
)

;; Unstake TRUST tokens after lock period
(define-public (unstake-trust)
  (let
    (
      (staker tx-sender)
      (current-block stacks-block-height)
      (stake-data (unwrap! (map-get? staking-records staker) ERR-INVALID-AMOUNT))
    )
    (asserts! (>= current-block (get unlock-height stake-data)) ERR-COOLDOWN-ACTIVE)
    (asserts! (> (get staked-amount stake-data) u0) ERR-INVALID-AMOUNT)

    ;; Mint back the staked tokens
    (try! (ft-mint? TRUST (get staked-amount stake-data) staker))

    ;; Clear stake record
    (map-delete staking-records staker)

    ;; Update metadata
    (match (map-get? trust-metadata staker)
      meta
      (map-set trust-metadata staker (merge meta {
        staked-amount: u0
      }))
      true
    )

    (ok (get staked-amount stake-data))
  )
)

;; Transfer TRUST tokens
(define-public (transfer-trust (amount uint) (recipient principal))
  (let
    (
      (sender tx-sender)
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (ft-transfer? TRUST amount sender recipient))
    (ok true)
  )
)

;; Deactivate operator (self or governance)
(define-public (deactivate-operator (operator principal))
  (begin
    (asserts! (or (is-eq tx-sender operator) (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? operators operator)) ERR-OPERATOR-NOT-FOUND)

    (match (map-get? operators operator)
      op-data
      (begin
        (map-set operators operator (merge op-data {
          is-active: false,
          last-updated: stacks-block-height
        }))
        (ok true)
      )
      ERR-OPERATOR-NOT-FOUND
    )
  )
)

;; Reactivate suspended operator (governance action)
(define-public (reactivate-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? operators operator)) ERR-OPERATOR-NOT-FOUND)

    (match (map-get? operators operator)
      op-data
      (begin
        (map-set operators operator (merge op-data {
          is-suspended: false,
          aggregate-score: SUSPENSION-THRESHOLD, ;; Reset to threshold
          last-updated: stacks-block-height
        }))
        (ok true)
      )
      ERR-OPERATOR-NOT-FOUND
    )
  )
)

;; =====================
;; READ-ONLY FUNCTIONS
;; =====================

;; Get operator details
(define-read-only (get-operator (operator principal))
  (map-get? operators operator)
)

;; Get operator trust score
(define-read-only (get-trust-score (operator principal))
  (match (map-get? operators operator)
    op-data (ok (get aggregate-score op-data))
    ERR-OPERATOR-NOT-FOUND
  )
)

;; Get total operators count
(define-read-only (get-total-operators)
  (var-get total-operators)
)

;; Get TRUST token balance
(define-read-only (get-trust-balance (account principal))
  (ft-get-balance TRUST account)
)

;; Get total TRUST supply
(define-read-only (get-total-trust-supply)
  (var-get total-trust-minted)
)

;; Get voter record
(define-read-only (get-voter-record (voter principal) (operator principal))
  (map-get? voter-records { voter: voter, operator: operator })
)

;; Get stake info
(define-read-only (get-stake-info (staker principal))
  (map-get? staking-records staker)
)

;; Get trust metadata
(define-read-only (get-trust-metadata (account principal))
  (map-get? trust-metadata account)
)

;; Check if address can vote for operator
(define-read-only (can-vote (voter principal) (operator principal))
  (let
    (
      (current-block stacks-block-height)
    )
    (if (is-eq voter operator)
      false
      (match (map-get? voter-records { voter: voter, operator: operator })
        vote-data (> current-block (+ (get last-vote-block vote-data) VOTE-COOLDOWN-BLOCKS))
        true
      )
    )
  )
)

;; Get vote weight for an account
(define-read-only (get-voting-power (account principal))
  (get-vote-weight account)
)

;; Check if operator is suspended
(define-read-only (is-operator-suspended (operator principal))
  (match (map-get? operators operator)
    op-data (get is-suspended op-data)
    false
  )
)

;; Get operator ranking metrics
(define-read-only (get-operator-metrics (operator principal))
  (match (map-get? operators operator)
    op-data (ok {
      score: (get aggregate-score op-data),
      total-trades: (get total-trades op-data),
      success-rate: (if (> (get total-trades op-data) u0)
        (/ (* (get successful-trades op-data) u100) (get total-trades op-data))
        u0),
      dispute-resolution-rate: (if (> (get disputes-filed op-data) u0)
        (/ (* (get disputes-resolved op-data) u100) (get disputes-filed op-data))
        u100),
      vote-count: (get vote-count op-data)
    })
    ERR-OPERATOR-NOT-FOUND
  )
)
