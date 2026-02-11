;; Community Solar Panel Insurance DAO
;; A decentralized insurance pool where members insure each other's solar equipment

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-policy-inactive (err u106))
(define-constant err-claim-not-pending (err u107))
(define-constant err-already-voted (err u108))
(define-constant err-insufficient-pool-balance (err u109))
(define-constant err-coverage-exceeded (err u110))
(define-constant err-premium-not-paid (err u111))

;; Data Variables
(define-data-var pool-balance uint u0)
(define-data-var total-policies uint u0)
(define-data-var total-claims uint u0)
(define-data-var base-premium-rate uint u5) ;; 5% base rate
(define-data-var max-coverage-amount uint u100000000000) ;; 100,000 STX in microSTX
(define-data-var min-votes-required uint u3)
(define-data-var next-claim-id uint u1)

;; Data Maps
(define-map policies
  principal
  {
    equipment-description: (string-ascii 256),
    installation-date: uint,
    coverage-amount: uint,
    premium-rate: uint,
    last-premium-payment: uint,
    total-premiums-paid: uint,
    is-active: bool,
    policy-start-block: uint
  }
)

(define-map claims
  uint
  {
    claimant: principal,
    damage-description: (string-ascii 512),
    claim-amount: uint,
    filing-block: uint,
    votes-for: uint,
    votes-against: uint,
    status: (string-ascii 20),
    processed-block: uint
  }
)

(define-map claim-votes
  { claim-id: uint, voter: principal }
  { vote: bool, vote-block: uint }
)

(define-map member-statistics
  principal
  {
    claims-filed: uint,
    claims-approved: uint,
    total-payouts-received: uint,
    votes-cast: uint
  }
)

;; Read-only functions
(define-read-only (get-pool-balance)
  (ok (var-get pool-balance))
)

(define-read-only (get-total-policies)
  (ok (var-get total-policies))
)

(define-read-only (get-total-claims)
  (ok (var-get total-claims))
)

(define-read-only (get-policy (member principal))
  (ok (map-get? policies member))
)

(define-read-only (get-claim (claim-id uint))
  (ok (map-get? claims claim-id))
)

(define-read-only (get-member-stats (member principal))
  (ok (map-get? member-statistics member))
)

(define-read-only (has-voted (claim-id uint) (voter principal))
  (ok (is-some (map-get? claim-votes { claim-id: claim-id, voter: voter })))
)

(define-read-only (get-premium-rate)
  (ok (var-get base-premium-rate))
)

(define-read-only (get-max-coverage)
  (ok (var-get max-coverage-amount))
)

(define-read-only (calculate-premium (coverage-amount uint))
  (ok (/ (* coverage-amount (var-get base-premium-rate)) u100))
)

(define-read-only (is-policy-active (member principal))
  (match (map-get? policies member)
    policy (ok (get is-active policy))
    (ok false)
  )
)

(define-read-only (get-claim-vote (claim-id uint) (voter principal))
  (ok (map-get? claim-votes { claim-id: claim-id, voter: voter }))
)

;; Private functions
(define-private (update-member-stats-on-claim (member principal))
  (let
    (
      (current-stats (default-to 
        { claims-filed: u0, claims-approved: u0, total-payouts-received: u0, votes-cast: u0 }
        (map-get? member-statistics member)
      ))
    )
    (map-set member-statistics member
      (merge current-stats { claims-filed: (+ (get claims-filed current-stats) u1) })
    )
  )
)

(define-private (update-member-stats-on-approval (member principal) (payout uint))
  (let
    (
      (current-stats (default-to 
        { claims-filed: u0, claims-approved: u0, total-payouts-received: u0, votes-cast: u0 }
        (map-get? member-statistics member)
      ))
    )
    (map-set member-statistics member
      (merge current-stats { 
        claims-approved: (+ (get claims-approved current-stats) u1),
        total-payouts-received: (+ (get total-payouts-received current-stats) payout)
      })
    )
  )
)

(define-private (update-member-stats-on-vote (member principal))
  (let
    (
      (current-stats (default-to 
        { claims-filed: u0, claims-approved: u0, total-payouts-received: u0, votes-cast: u0 }
        (map-get? member-statistics member)
      ))
    )
    (map-set member-statistics member
      (merge current-stats { votes-cast: (+ (get votes-cast current-stats) u1) })
    )
  )
)

;; Public functions
(define-public (register-policy 
  (equipment-description (string-ascii 256))
  (coverage-amount uint)
  (installation-date uint)
)
  (let
    (
      (member tx-sender)
      (premium (unwrap! (calculate-premium coverage-amount) err-invalid-amount))
    )
    (asserts! (is-none (map-get? policies member)) err-already-exists)
    (asserts! (<= coverage-amount (var-get max-coverage-amount)) err-coverage-exceeded)
    (asserts! (> coverage-amount u0) err-invalid-amount)
    
    (try! (stx-transfer? premium member (as-contract tx-sender)))
    
    (map-set policies member {
      equipment-description: equipment-description,
      installation-date: installation-date,
      coverage-amount: coverage-amount,
      premium-rate: (var-get base-premium-rate),
      last-premium-payment: stacks-block-height,
      total-premiums-paid: premium,
      is-active: true,
      policy-start-block: stacks-block-height
    })
    
    (var-set pool-balance (+ (var-get pool-balance) premium))
    (var-set total-policies (+ (var-get total-policies) u1))
    
    (ok true)
  )
)

(define-public (pay-premium)
  (let
    (
      (member tx-sender)
      (policy (unwrap! (map-get? policies member) err-not-found))
      (premium (unwrap! (calculate-premium (get coverage-amount policy)) err-invalid-amount))
    )
    (asserts! (get is-active policy) err-policy-inactive)
    
    (try! (stx-transfer? premium member (as-contract tx-sender)))
    
    (map-set policies member
      (merge policy {
        last-premium-payment: stacks-block-height,
        total-premiums-paid: (+ (get total-premiums-paid policy) premium)
      })
    )
    
    (var-set pool-balance (+ (var-get pool-balance) premium))
    
    (ok premium)
  )
)

(define-public (file-claim
  (damage-description (string-ascii 512))
  (claim-amount uint)
)
  (let
    (
      (claimant tx-sender)
      (policy (unwrap! (map-get? policies claimant) err-not-found))
      (claim-id (var-get next-claim-id))
    )
    (asserts! (get is-active policy) err-policy-inactive)
    (asserts! (<= claim-amount (get coverage-amount policy)) err-coverage-exceeded)
    (asserts! (> claim-amount u0) err-invalid-amount)
    (asserts! (>= stacks-block-height (+ (get last-premium-payment policy) u1)) err-premium-not-paid)
    
    (map-set claims claim-id {
      claimant: claimant,
      damage-description: damage-description,
      claim-amount: claim-amount,
      filing-block: stacks-block-height,
      votes-for: u0,
      votes-against: u0,
      status: "pending",
      processed-block: u0
    })
    
    (var-set next-claim-id (+ claim-id u1))
    (var-set total-claims (+ (var-get total-claims) u1))
    (update-member-stats-on-claim claimant)
    
    (ok claim-id)
  )
)

(define-public (vote-on-claim (claim-id uint) (vote-for bool))
  (let
    (
      (voter tx-sender)
      (claim (unwrap! (map-get? claims claim-id) err-not-found))
      (voter-policy (unwrap! (map-get? policies voter) err-not-found))
    )
    (asserts! (get is-active voter-policy) err-policy-inactive)
    (asserts! (is-eq (get status claim) "pending") err-claim-not-pending)
    (asserts! (is-none (map-get? claim-votes { claim-id: claim-id, voter: voter })) err-already-voted)
    (asserts! (not (is-eq voter (get claimant claim))) err-unauthorized)
    
    (map-set claim-votes 
      { claim-id: claim-id, voter: voter }
      { vote: vote-for, vote-block: stacks-block-height }
    )
    
    (if vote-for
      (map-set claims claim-id
        (merge claim { votes-for: (+ (get votes-for claim) u1) })
      )
      (map-set claims claim-id
        (merge claim { votes-against: (+ (get votes-against claim) u1) })
      )
    )
    
    (update-member-stats-on-vote voter)
    
    (ok true)
  )
)

(define-public (process-approved-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? claims claim-id) err-not-found))
      (claimant (get claimant claim))
      (claim-amount (get claim-amount claim))
      (votes-for (get votes-for claim))
    )
    (asserts! (is-eq (get status claim) "pending") err-claim-not-pending)
    (asserts! (>= votes-for (var-get min-votes-required)) err-unauthorized)
    (asserts! (>= (var-get pool-balance) claim-amount) err-insufficient-pool-balance)
    
    (try! (as-contract (stx-transfer? claim-amount tx-sender claimant)))
    
    (map-set claims claim-id
      (merge claim {
        status: "approved",
        processed-block: stacks-block-height
      })
    )
    
    (var-set pool-balance (- (var-get pool-balance) claim-amount))
    (update-member-stats-on-approval claimant claim-amount)
    
    (ok claim-amount)
  )
)

(define-public (reject-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? claims claim-id) err-not-found))
      (votes-against (get votes-against claim))
    )
    (asserts! (is-eq (get status claim) "pending") err-claim-not-pending)
    (asserts! (>= votes-against (var-get min-votes-required)) err-unauthorized)
    
    (map-set claims claim-id
      (merge claim {
        status: "rejected",
        processed-block: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (deactivate-policy)
  (let
    (
      (member tx-sender)
      (policy (unwrap! (map-get? policies member) err-not-found))
    )
    (asserts! (get is-active policy) err-policy-inactive)
    
    (map-set policies member
      (merge policy { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (reactivate-policy)
  (let
    (
      (member tx-sender)
      (policy (unwrap! (map-get? policies member) err-not-found))
      (premium (unwrap! (calculate-premium (get coverage-amount policy)) err-invalid-amount))
    )
    (asserts! (not (get is-active policy)) err-already-exists)
    
    (try! (stx-transfer? premium member (as-contract tx-sender)))
    
    (map-set policies member
      (merge policy {
        is-active: true,
        last-premium-payment: stacks-block-height,
        total-premiums-paid: (+ (get total-premiums-paid policy) premium)
      })
    )
    
    (var-set pool-balance (+ (var-get pool-balance) premium))
    
    (ok true)
  )
)

;; Admin functions
(define-public (update-premium-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate u100) err-invalid-amount)
    (var-set base-premium-rate new-rate)
    (ok true)
  )
)

(define-public (update-max-coverage (new-max uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-max u0) err-invalid-amount)
    (var-set max-coverage-amount new-max)
    (ok true)
  )
)

(define-public (update-min-votes (new-min uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-min u0) err-invalid-amount)
    (var-set min-votes-required new-min)
    (ok true)
  )
)

(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get pool-balance)) err-insufficient-pool-balance)
    
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set pool-balance (- (var-get pool-balance) amount))
    
    (ok true)
  )
)

;; title: solar-insurance-pool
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

