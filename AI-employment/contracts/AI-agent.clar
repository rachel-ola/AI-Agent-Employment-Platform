;; AI Agent Employment Platform Smart Contract
;; A decentralized platform for hiring and managing AI agents

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-job-completed (err u106))
(define-constant err-job-active (err u107))
(define-constant err-invalid-rating (err u108))
(define-constant err-invalid-input (err u109))

;; Data Variables
(define-data-var platform-fee-percentage uint u5)
(define-data-var total-jobs uint u0)
(define-data-var total-agents uint u0)
(define-data-var platform-paused bool false)

;; Data Maps
(define-map agents
    principal
    {
        name: (string-ascii 50),
        specialty: (string-ascii 100),
        hourly-rate: uint,
        total-jobs: uint,
        rating: uint,
        active: bool,
        registration-block: uint
    }
)

(define-map jobs
    uint
    {
        employer: principal,
        agent: (optional principal),
        title: (string-ascii 100),
        description: (string-ascii 500),
        budget: uint,
        escrow: uint,
        status: (string-ascii 20),
        created-at: uint,
        completed-at: (optional uint)
    }
)

(define-map job-applications
    {job-id: uint, agent: principal}
    {
        proposal: (string-ascii 300),
        bid-amount: uint,
        applied-at: uint
    }
)

(define-map job-reviews
    uint
    {
        rating: uint,
        review: (string-ascii 300),
        reviewer: principal
    }
)

(define-map agent-earnings principal uint)
(define-map platform-revenue principal uint)

;; Read-only functions
(define-read-only (get-agent (agent principal))
    (map-get? agents agent)
)

(define-read-only (get-job (job-id uint))
    (map-get? jobs job-id)
)

(define-read-only (get-application (job-id uint) (agent principal))
    (map-get? job-applications {job-id: job-id, agent: agent})
)

(define-read-only (get-job-review (job-id uint))
    (map-get? job-reviews job-id)
)

(define-read-only (get-agent-earnings (agent principal))
    (default-to u0 (map-get? agent-earnings agent))
)

(define-read-only (get-platform-fee)
    (var-get platform-fee-percentage)
)

(define-read-only (get-total-jobs)
    (var-get total-jobs)
)

(define-read-only (get-total-agents)
    (var-get total-agents)
)

(define-read-only (is-platform-paused)
    (var-get platform-paused)
)

;; Private functions
(define-private (calculate-platform-fee (amount uint))
    (/ (* amount (var-get platform-fee-percentage)) u100)
)

;; Public functions
(define-public (register-agent (name (string-ascii 50)) (specialty (string-ascii 100)) (hourly-rate uint))
    (let ((agent tx-sender))
        (asserts! (not (var-get platform-paused)) err-invalid-status)
        (asserts! (is-none (map-get? agents agent)) err-already-exists)
        (asserts! (> hourly-rate u0) err-insufficient-funds)
        (map-set agents agent {
            name: name,
            specialty: specialty,
            hourly-rate: hourly-rate,
            total-jobs: u0,
            rating: u0,
            active: true,
            registration-block: block-height
        })
        (var-set total-agents (+ (var-get total-agents) u1))
        (ok true)
    )
)

(define-public (update-agent-profile (hourly-rate uint) (active bool))
    (let ((agent tx-sender)
          (agent-data (unwrap! (map-get? agents agent) err-not-found)))
        (asserts! (not (var-get platform-paused)) err-invalid-status)
        (asserts! (> hourly-rate u0) err-insufficient-funds)
        (map-set agents agent (merge agent-data {
            hourly-rate: hourly-rate,
            active: active
        }))
        (ok true)
    )
)

(define-public (post-job (title (string-ascii 100)) (description (string-ascii 500)) (budget uint))
    (let ((job-id (+ (var-get total-jobs) u1))
          (employer tx-sender))
        (asserts! (not (var-get platform-paused)) err-invalid-status)
        (asserts! (> budget u0) err-insufficient-funds)
        (try! (stx-transfer? budget employer (as-contract tx-sender)))
        (map-set jobs job-id {
            employer: employer,
            agent: none,
            title: title,
            description: description,
            budget: budget,
            escrow: budget,
            status: "open",
            created-at: block-height,
            completed-at: none
        })
        (var-set total-jobs job-id)
        (ok job-id)
    )
)

(define-public (apply-to-job (job-id uint) (proposal (string-ascii 300)) (bid-amount uint))
    (let ((agent tx-sender)
          (job (unwrap! (map-get? jobs job-id) err-not-found))
          (agent-data (unwrap! (map-get? agents agent) err-not-found)))
        (asserts! (not (var-get platform-paused)) err-invalid-status)
        (asserts! (get active agent-data) err-invalid-status)
        (asserts! (is-eq (get status job) "open") err-invalid-status)
        (asserts! (<= bid-amount (get budget job)) err-insufficient-funds)
        (asserts! (is-none (map-get? job-applications {job-id: job-id, agent: agent})) err-already-exists)
        (map-set job-applications {job-id: job-id, agent: agent} {
            proposal: proposal,
            bid-amount: bid-amount,
            applied-at: block-height
        })
        (ok true)
    )
)

(define-public (hire-agent (job-id uint) (agent principal))
    (let ((job (unwrap! (map-get? jobs job-id) err-not-found))
          (application (unwrap! (map-get? job-applications {job-id: job-id, agent: agent}) err-not-found)))
        (asserts! (not (var-get platform-paused)) err-invalid-status)
        (asserts! (is-eq tx-sender (get employer job)) err-unauthorized)
        (asserts! (is-eq (get status job) "open") err-invalid-status)
        (map-set jobs job-id (merge job {
            agent: (some agent),
            status: "in-progress",
            escrow: (get bid-amount application)
        }))
        (ok true)
    )
)

(define-public (complete-job (job-id uint))
    (let ((job (unwrap! (map-get? jobs job-id) err-not-found))
          (agent-principal (unwrap! (get agent job) err-not-found)))
        (asserts! (not (var-get platform-paused)) err-invalid-status)
        (asserts! (is-eq tx-sender agent-principal) err-unauthorized)
        (asserts! (is-eq (get status job) "in-progress") err-invalid-status)
        (map-set jobs job-id (merge job {
            status: "pending-review"
        }))
        (ok true)
    )
)

(define-public (approve-completion (job-id uint) (rating uint) (review (string-ascii 300)))
    (let ((job (unwrap! (map-get? jobs job-id) err-not-found))
          (agent-principal (unwrap! (get agent job) err-not-found))
          (agent-data (unwrap! (map-get? agents agent-principal) err-not-found))
          (escrow-amount (get escrow job))
          (platform-fee (calculate-platform-fee escrow-amount))
          (agent-payment (- escrow-amount platform-fee)))
        (asserts! (not (var-get platform-paused)) err-invalid-status)
        (asserts! (is-eq tx-sender (get employer job)) err-unauthorized)
        (asserts! (is-eq (get status job) "pending-review") err-invalid-status)
        (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-rating)
        (try! (as-contract (stx-transfer? agent-payment tx-sender agent-principal)))
        (map-set agent-earnings agent-principal 
            (+ (default-to u0 (map-get? agent-earnings agent-principal)) agent-payment))
        (let ((current-rating (get rating agent-data))
              (agent-jobs (get total-jobs agent-data))
              (new-rating (if (is-eq current-rating u0)
                            rating
                            (/ (+ (* current-rating agent-jobs) rating) (+ agent-jobs u1)))))
            (map-set agents agent-principal (merge agent-data {
                total-jobs: (+ agent-jobs u1),
                rating: new-rating
            }))
        )
        (map-set job-reviews job-id {
            rating: rating,
            review: review,
            reviewer: tx-sender
        })
        (map-set jobs job-id (merge job {
            status: "completed",
            completed-at: (some block-height)
        }))
        (ok true)
    )
)

(define-public (cancel-job (job-id uint))
    (let ((job (unwrap! (map-get? jobs job-id) err-not-found))
          (escrow-amount (get escrow job)))
        (asserts! (not (var-get platform-paused)) err-invalid-status)
        (asserts! (is-eq tx-sender (get employer job)) err-unauthorized)
        (asserts! (is-eq (get status job) "open") err-invalid-status)
        (try! (as-contract (stx-transfer? escrow-amount tx-sender (get employer job))))
        (map-set jobs job-id (merge job {
            status: "cancelled"
        }))
        (ok true)
    )
)

(define-public (withdraw-earnings)
    (let ((agent tx-sender)
          (earnings (default-to u0 (map-get? agent-earnings agent))))
        (asserts! (> earnings u0) err-insufficient-funds)
        (map-delete agent-earnings agent)
        (ok earnings)
    )
)

;; Admin functions
(define-public (set-platform-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-fee u20) err-invalid-status)
        (var-set platform-fee-percentage new-fee)
        (ok true)
    )
)

(define-public (toggle-platform-pause)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set platform-paused (not (var-get platform-paused)))
        (ok (var-get platform-paused))
    )
)

(define-public (emergency-withdraw (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (var-get platform-paused) err-invalid-status)
        (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
        (ok true)
    )
)