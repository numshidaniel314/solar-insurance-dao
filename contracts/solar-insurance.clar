;; Community Solar Panel Insurance DAO
;; A mutual insurance pool for solar panel owners to protect each other's equipment

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-equipment-not-found (err u105))
(define-constant err-claim-not-found (err u106))
(define-constant err-already-voted (err u107))
(define-constant err-claim-not-pending (err u108))
(define-constant err-premium-not-due (err u109))
(define-constant err-premium-overdue (err u110))
(define-constant err-invalid-equipment (err u111))
(define-constant err-claim-too-large (err u112))
(define-constant err-not-active-member (err u113))
(define-constant err-insufficient-pool-balance (err u114))
(define-constant err-voting-closed (err u115))

;; Configuration constants
(define-constant minimum-join-amount u1000000)
(define-constant base-premium-rate u5)
(define-constant premium-period-blocks u4320)
(define-constant voting-period-blocks u1440)
(define-constant minimum-reputation u0)
(define-constant maximum-claim-amount u100000000)
(define-constant quorum-percentage u30)
(define-constant approval-threshold u60)

;; Data Variables
(define-data-var total-pool-balance uint u0)
(define-data-var total-members uint u0)
(define-data-var total-equipment-registered uint u0)
(define-data-var total-claims-filed uint u0)
(define-data-var next-equipment-id uint u1)
(define-data-var next-claim-id uint u1)
(define-data-var base-premium-multiplier uint u100)

;; Data Maps
(define-map members
  principal
  {
    joined-at: uint,
    reputation-score: uint,
    total-contributed: uint,
    total-claims-filed: uint,
    total-claims-approved: uint,
    active: bool,
    last-premium-payment: uint,
    equipment-count: uint
  }
)

(define-map equipment
  uint
  {
    owner: principal,
    equipment-type: (string-ascii 50),
    capacity-watts: uint,
    installation-date: uint,
    estimated-value: uint,
    coverage-amount: uint,
    monthly-premium: uint,
    active: bool,
    last-inspection: uint,
    serial-number: (string-ascii 100)
  }
)

(define-map claims
  uint
  {
    claimant: principal,
    equipment-id: uint,
    claim-amount: uint,
    damage-description: (string-ascii 500),
    filed-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    total-voters: uint,
    status: (string-ascii 20),
    processed-at: uint
  }
)

(define-map claim-votes
  { claim-id: uint, voter: principal }
  { vote: bool, weight: uint }
)

(define-map member-equipment
  { member: principal, equipment-id: uint }
  bool
)

(define-map premium-payments
  { member: principal, period: uint }
  { amount: uint, paid-at: uint }
)

;; Private Functions

(define-private (calculate-premium (equipment-value uint))
  (/ (* equipment-value base-premium-rate (var-get base-premium-multiplier)) u10000)
)

(define-private (calculate-voting-power (member principal))
  (let
    (
      (member-data (unwrap! (map-get? members member) u0))
      (base-power u100)
      (reputation-bonus (/ (get reputation-score member-data) u10))
    )
    (+ base-power reputation-bonus)
  )
)

(define-private (is-member-active (member principal))
  (match (map-get? members member)
    member-data (get active member-data)
    false
  )
)

(define-private (has-premium-due (member principal))
  (match (map-get? members member)
    member-data
      (> (- stacks-block-height (get last-premium-payment member-data)) premium-period-blocks)
    false
  )
)

(define-private (update-pool-balance (amount uint) (add bool))
  (if add
    (var-set total-pool-balance (+ (var-get total-pool-balance) amount))
    (var-set total-pool-balance (- (var-get total-pool-balance) amount))
  )
)

(define-private (calculate-quorum)
  (/ (* (var-get total-members) quorum-percentage) u100)
)

(define-private (calculate-approval-votes (total-votes uint))
  (/ (* total-votes approval-threshold) u100)
)

;; Public Functions

(define-public (join-pool (initial-contribution uint))
  (let
    (
      (member tx-sender)
      (existing-member (map-get? members member))
    )
    (asserts! (is-none existing-member) err-already-member)
    (asserts! (>= initial-contribution minimum-join-amount) err-invalid-amount)
    
    (try! (stx-transfer? initial-contribution member (as-contract tx-sender)))
    
    (map-set members member
      {
        joined-at: stacks-block-height,
        reputation-score: u100,
        total-contributed: initial-contribution,
        total-claims-filed: u0,
        total-claims-approved: u0,
        active: true,
        last-premium-payment: stacks-block-height,
        equipment-count: u0
      }
    )
    
    (update-pool-balance initial-contribution true)
    (var-set total-members (+ (var-get total-members) u1))
    (ok true)
  )
)

(define-public (register-equipment
  (equipment-type (string-ascii 50))
  (capacity-watts uint)
  (installation-date uint)
  (estimated-value uint)
  (serial-number (string-ascii 100))
)
  (let
    (
      (member tx-sender)
      (member-data (unwrap! (map-get? members member) err-not-member))
      (equipment-id (var-get next-equipment-id))
      (coverage-amount estimated-value)
      (monthly-premium (calculate-premium estimated-value))
    )
    (asserts! (get active member-data) err-not-active-member)
    (asserts! (> estimated-value u0) err-invalid-amount)
    (asserts! (> capacity-watts u0) err-invalid-equipment)
    
    (map-set equipment equipment-id
      {
        owner: member,
        equipment-type: equipment-type,
        capacity-watts: capacity-watts,
        installation-date: installation-date,
        estimated-value: estimated-value,
        coverage-amount: coverage-amount,
        monthly-premium: monthly-premium,
        active: true,
        last-inspection: stacks-block-height,
        serial-number: serial-number
      }
    )
    
    (map-set member-equipment { member: member, equipment-id: equipment-id } true)
    
    (map-set members member
      (merge member-data { equipment-count: (+ (get equipment-count member-data) u1) })
    )
    
    (var-set next-equipment-id (+ equipment-id u1))
    (var-set total-equipment-registered (+ (var-get total-equipment-registered) u1))
    (ok equipment-id)
  )
)

(define-public (pay-premium (equipment-id uint))
  (let
    (
      (member tx-sender)
      (equipment-data (unwrap! (map-get? equipment equipment-id) err-equipment-not-found))
      (member-data (unwrap! (map-get? members member) err-not-member))
      (premium-amount (get monthly-premium equipment-data))
      (current-period (/ stacks-block-height premium-period-blocks))
    )
    (asserts! (is-eq (get owner equipment-data) member) err-owner-only)
    (asserts! (get active equipment-data) err-invalid-equipment)
    
    (try! (stx-transfer? premium-amount member (as-contract tx-sender)))
    
    (map-set premium-payments
      { member: member, period: current-period }
      { amount: premium-amount, paid-at: stacks-block-height }
    )
    
    (map-set members member
      (merge member-data 
        {
          last-premium-payment: stacks-block-height,
          total-contributed: (+ (get total-contributed member-data) premium-amount)
        }
      )
    )
    
    (update-pool-balance premium-amount true)
    (ok true)
  )
)

(define-public (file-claim
  (equipment-id uint)
  (claim-amount uint)
  (damage-description (string-ascii 500))
)
  (let
    (
      (member tx-sender)
      (equipment-data (unwrap! (map-get? equipment equipment-id) err-equipment-not-found))
      (member-data (unwrap! (map-get? members member) err-not-member))
      (claim-id (var-get next-claim-id))
      (voting-ends (+ stacks-block-height voting-period-blocks))
    )
    (asserts! (is-eq (get owner equipment-data) member) err-owner-only)
    (asserts! (get active member-data) err-not-active-member)
    (asserts! (not (has-premium-due member)) err-premium-overdue)
    (asserts! (> claim-amount u0) err-invalid-amount)
    (asserts! (<= claim-amount maximum-claim-amount) err-claim-too-large)
    (asserts! (<= claim-amount (get coverage-amount equipment-data)) err-claim-too-large)
    
    (map-set claims claim-id
      {
        claimant: member,
        equipment-id: equipment-id,
        claim-amount: claim-amount,
        damage-description: damage-description,
        filed-at: stacks-block-height,
        voting-ends-at: voting-ends,
        votes-for: u0,
        votes-against: u0,
        total-voters: u0,
        status: "pending",
        processed-at: u0
      }
    )
    
    (map-set members member
      (merge member-data { total-claims-filed: (+ (get total-claims-filed member-data) u1) })
    )
    
    (var-set next-claim-id (+ claim-id u1))
    (var-set total-claims-filed (+ (var-get total-claims-filed) u1))
    (ok claim-id)
  )
)

(define-public (vote-on-claim (claim-id uint) (vote-for bool))
  (let
    (
      (voter tx-sender)
      (voter-data (unwrap! (map-get? members voter) err-not-member))
      (claim-data (unwrap! (map-get? claims claim-id) err-claim-not-found))
      (existing-vote (map-get? claim-votes { claim-id: claim-id, voter: voter }))
      (voting-power (calculate-voting-power voter))
    )
    (asserts! (get active voter-data) err-not-active-member)
    (asserts! (is-eq (get status claim-data) "pending") err-claim-not-pending)
    (asserts! (<= stacks-block-height (get voting-ends-at claim-data)) err-voting-closed)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (not (is-eq voter (get claimant claim-data))) err-owner-only)
    
    (map-set claim-votes
      { claim-id: claim-id, voter: voter }
      { vote: vote-for, weight: voting-power }
    )
    
    (map-set claims claim-id
      (merge claim-data
        {
          votes-for: (if vote-for (+ (get votes-for claim-data) voting-power) (get votes-for claim-data)),
          votes-against: (if vote-for (get votes-against claim-data) (+ (get votes-against claim-data) voting-power)),
          total-voters: (+ (get total-voters claim-data) u1)
        }
      )
    )
    
    (ok true)
  )
)

(define-public (process-claim (claim-id uint))
  (let
    (
      (claim-data (unwrap! (map-get? claims claim-id) err-claim-not-found))
      (claimant (get claimant claim-data))
      (claim-amount (get claim-amount claim-data))
      (total-votes (+ (get votes-for claim-data) (get votes-against claim-data)))
      (required-quorum (calculate-quorum))
      (required-approval (calculate-approval-votes total-votes))
      (claimant-data (unwrap! (map-get? members claimant) err-not-member))
    )
    (asserts! (is-eq (get status claim-data) "pending") err-claim-not-pending)
    (asserts! (> stacks-block-height (get voting-ends-at claim-data)) err-voting-closed)
    (asserts! (>= (get total-voters claim-data) required-quorum) err-insufficient-pool-balance)
    
    (if (>= (get votes-for claim-data) required-approval)
      (begin
        (asserts! (>= (var-get total-pool-balance) claim-amount) err-insufficient-pool-balance)
        (try! (as-contract (stx-transfer? claim-amount tx-sender claimant)))
        (update-pool-balance claim-amount false)
        
        (map-set claims claim-id
          (merge claim-data { status: "approved", processed-at: stacks-block-height })
        )
        
        (map-set members claimant
          (merge claimant-data
            {
              total-claims-approved: (+ (get total-claims-approved claimant-data) u1),
              reputation-score: (+ (get reputation-score claimant-data) u10)
            }
          )
        )
        (ok true)
      )
      (begin
        (map-set claims claim-id
          (merge claim-data { status: "rejected", processed-at: stacks-block-height })
        )
        
        (map-set members claimant
          (merge claimant-data
            {
              reputation-score: (if (> (get reputation-score claimant-data) u20)
                (- (get reputation-score claimant-data) u20)
                u0
              )
            }
          )
        )
        (ok false)
      )
    )
  )
)

(define-public (update-equipment-status (equipment-id uint) (active-status bool))
  (let
    (
      (member tx-sender)
      (equipment-data (unwrap! (map-get? equipment equipment-id) err-equipment-not-found))
    )
    (asserts! (is-eq (get owner equipment-data) member) err-owner-only)
    
    (map-set equipment equipment-id
      (merge equipment-data { active: active-status })
    )
    (ok true)
  )
)

(define-public (update-premium-multiplier (new-multiplier uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set base-premium-multiplier new-multiplier)
    (ok true)
  )
)

;; Read-Only Functions

(define-read-only (get-member-info (member principal))
  (ok (map-get? members member))
)

(define-read-only (get-equipment-details (equipment-id uint))
  (ok (map-get? equipment equipment-id))
)

(define-read-only (get-claim-status (claim-id uint))
  (ok (map-get? claims claim-id))
)

(define-read-only (get-pool-balance)
  (ok (var-get total-pool-balance))
)

(define-read-only (get-total-members)
  (ok (var-get total-members))
)

(define-read-only (get-total-equipment)
  (ok (var-get total-equipment-registered))
)

(define-read-only (get-total-claims)
  (ok (var-get total-claims-filed))
)

(define-read-only (calculate-equipment-premium (equipment-value uint))
  (ok (calculate-premium equipment-value))
)

(define-read-only (get-voting-power-for-member (member principal))
  (ok (calculate-voting-power member))
)

(define-read-only (is-premium-due (member principal))
  (ok (has-premium-due member))
)

(define-read-only (get-member-vote (claim-id uint) (voter principal))
  (ok (map-get? claim-votes { claim-id: claim-id, voter: voter }))
)

(define-read-only (get-premium-payment (member principal) (period uint))
  (ok (map-get? premium-payments { member: member, period: period }))
)

(define-read-only (owns-equipment (member principal) (equipment-id uint))
  (ok (default-to false (map-get? member-equipment { member: member, equipment-id: equipment-id })))
)

(define-read-only (get-contract-stats)
  (ok {
    total-pool-balance: (var-get total-pool-balance),
    total-members: (var-get total-members),
    total-equipment: (var-get total-equipment-registered),
    total-claims: (var-get total-claims-filed),
    base-premium-multiplier: (var-get base-premium-multiplier)
  })
)

;; title: solar-insurance
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

