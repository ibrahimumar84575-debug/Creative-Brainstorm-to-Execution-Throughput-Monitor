;; title: idea-to-first-commit-latency
;; version: 1.0.0
;; summary: Times the gap from spark to repo initialization
;; description: Tracks the temporal distance between idea conception and first commit,
;;              enabling teams to measure and optimize their ideation-to-execution velocity.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-timestamp (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-state (err u105))

;; Maximum latency threshold in blocks (approximately 30 days)
(define-constant max-latency-threshold u4320)

;; data vars
(define-data-var idea-counter uint u0)
(define-data-var total-ideas uint u0)
(define-data-var total-completed-ideas uint u0)
(define-data-var cumulative-latency uint u0)

;; data maps
;; Main idea registry - tracks each idea with its metadata
(define-map ideas
  { idea-id: uint }
  {
    owner: principal,
    title: (string-ascii 256),
    created-at: uint,
    first-commit-at: (optional uint),
    latency: (optional uint),
    status: (string-ascii 20),
    team-id: (optional uint)
  }
)

;; User idea tracking - maps users to their ideas
(define-map user-ideas
  { user: principal, idea-id: uint }
  { active: bool }
)

;; Team metrics aggregation
(define-map team-metrics
  { team-id: uint }
  {
    total-ideas: uint,
    completed-ideas: uint,
    average-latency: uint,
    team-name: (string-ascii 128)
  }
)

;; Team membership
(define-map team-members
  { team-id: uint, member: principal }
  { role: (string-ascii 20), joined-at: uint }
)

;; Historical trend tracking - stores daily metrics
(define-map daily-metrics
  { date: uint }
  {
    ideas-registered: uint,
    commits-logged: uint,
    average-latency: uint
  }
)

;; public functions

;; Register a new idea with timestamp
(define-public (register-idea (title (string-ascii 256)) (team-id (optional uint)))
  (let
    (
      (idea-id (+ (var-get idea-counter) u1))
      (current-height stacks-block-height)
    )
    ;; Validate title is not empty
    (asserts! (> (len title) u0) err-invalid-state)
    
    ;; Store the idea
    (map-set ideas
      { idea-id: idea-id }
      {
        owner: tx-sender,
        title: title,
        created-at: current-height,
        first-commit-at: none,
        latency: none,
        status: "pending",
        team-id: team-id
      }
    )
    
    ;; Track user's idea
    (map-set user-ideas
      { user: tx-sender, idea-id: idea-id }
      { active: true }
    )
    
    ;; Update counters
    (var-set idea-counter idea-id)
    (var-set total-ideas (+ (var-get total-ideas) u1))
    
    ;; Update daily metrics
    (update-daily-idea-count current-height)
    
    ;; Update team metrics if team is specified
    (match team-id
      team (update-team-idea-count team)
      true
    )
    
    (ok idea-id)
  )
)

;; Log the first commit for an idea and calculate latency
(define-public (log-first-commit (idea-id uint))
  (let
    (
      (idea (unwrap! (map-get? ideas { idea-id: idea-id }) err-not-found))
      (current-height stacks-block-height)
      (created-at (get created-at idea))
      (calculated-latency (- current-height created-at))
    )
    ;; Ensure caller is the idea owner or team member
    (asserts! (or 
      (is-eq tx-sender (get owner idea))
      (is-team-member idea-id tx-sender)
    ) err-unauthorized)
    
    ;; Ensure commit hasn't been logged yet
    (asserts! (is-none (get first-commit-at idea)) err-already-exists)
    
    ;; Ensure timestamp is valid
    (asserts! (>= current-height created-at) err-invalid-timestamp)
    
    ;; Update the idea with commit information
    (map-set ideas
      { idea-id: idea-id }
      (merge idea {
        first-commit-at: (some current-height),
        latency: (some calculated-latency),
        status: "committed"
      })
    )
    
    ;; Update global metrics
    (var-set total-completed-ideas (+ (var-get total-completed-ideas) u1))
    (var-set cumulative-latency (+ (var-get cumulative-latency) calculated-latency))
    
    ;; Update daily metrics
    (update-daily-commit-count current-height calculated-latency)
    
    ;; Update team metrics if applicable
    (match (get team-id idea)
      team (update-team-latency team calculated-latency)
      true
    )
    
    (ok calculated-latency)
  )
)

;; Create a new team
(define-public (create-team (team-id uint) (team-name (string-ascii 128)))
  (begin
    ;; Ensure team doesn't already exist
    (asserts! (is-none (map-get? team-metrics { team-id: team-id })) err-already-exists)
    
    ;; Create team
    (map-set team-metrics
      { team-id: team-id }
      {
        total-ideas: u0,
        completed-ideas: u0,
        average-latency: u0,
        team-name: team-name
      }
    )
    
    ;; Add creator as team member
    (map-set team-members
      { team-id: team-id, member: tx-sender }
      { role: "owner", joined-at: stacks-block-height }
    )
    
    (ok team-id)
  )
)

;; Add a member to a team
(define-public (add-team-member (team-id uint) (member principal) (role (string-ascii 20)))
  (let
    (
      (caller-membership (map-get? team-members { team-id: team-id, member: tx-sender }))
    )
    ;; Ensure caller is a team owner
    (asserts! (is-some caller-membership) err-unauthorized)
    (asserts! (is-eq (get role (unwrap-panic caller-membership)) "owner") err-unauthorized)
    
    ;; Add the new member
    (map-set team-members
      { team-id: team-id, member: member }
      { role: role, joined-at: stacks-block-height }
    )
    
    (ok true)
  )
)

;; Mark an idea as abandoned
(define-public (abandon-idea (idea-id uint))
  (let
    (
      (idea (unwrap! (map-get? ideas { idea-id: idea-id }) err-not-found))
    )
    ;; Ensure caller is the owner
    (asserts! (is-eq tx-sender (get owner idea)) err-unauthorized)
    
    ;; Update status
    (map-set ideas
      { idea-id: idea-id }
      (merge idea { status: "abandoned" })
    )
    
    (ok true)
  )
)

;; read only functions

;; Get idea details
(define-read-only (get-idea (idea-id uint))
  (ok (map-get? ideas { idea-id: idea-id }))
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-ideas: (var-get total-ideas),
    completed-ideas: (var-get total-completed-ideas),
    average-latency: (if (> (var-get total-completed-ideas) u0)
      (/ (var-get cumulative-latency) (var-get total-completed-ideas))
      u0
    ),
    survival-rate: (if (> (var-get total-ideas) u0)
      (/ (* (var-get total-completed-ideas) u100) (var-get total-ideas))
      u0
    )
  })
)

;; Get team metrics
(define-read-only (get-team-metrics (team-id uint))
  (ok (map-get? team-metrics { team-id: team-id }))
)

;; Get daily metrics
(define-read-only (get-daily-metrics (date uint))
  (ok (map-get? daily-metrics { date: date }))
)

;; Check if user is team member
(define-read-only (is-team-member-check (team-id uint) (member principal))
  (ok (is-some (map-get? team-members { team-id: team-id, member: member })))
)

;; Get idea count for user
(define-read-only (get-user-idea-count (user principal))
  (ok (var-get total-ideas))
)

;; private functions

;; Check if a principal is a team member for an idea
(define-private (is-team-member (idea-id uint) (member principal))
  (let
    (
      (idea (unwrap! (map-get? ideas { idea-id: idea-id }) false))
    )
    (match (get team-id idea)
      team (is-some (map-get? team-members { team-id: team, member: member }))
      false
    )
  )
)

;; Update daily idea registration count
(define-private (update-daily-idea-count (date uint))
  (let
    (
      (current-metrics (default-to 
        { ideas-registered: u0, commits-logged: u0, average-latency: u0 }
        (map-get? daily-metrics { date: date })
      ))
    )
    (map-set daily-metrics
      { date: date }
      (merge current-metrics {
        ideas-registered: (+ (get ideas-registered current-metrics) u1)
      })
    )
  )
)

;; Update daily commit count and latency
(define-private (update-daily-commit-count (date uint) (latency uint))
  (let
    (
      (current-metrics (default-to 
        { ideas-registered: u0, commits-logged: u0, average-latency: u0 }
        (map-get? daily-metrics { date: date })
      ))
      (new-commit-count (+ (get commits-logged current-metrics) u1))
      (new-avg-latency (/ (+ (* (get average-latency current-metrics) (get commits-logged current-metrics)) latency) new-commit-count))
    )
    (map-set daily-metrics
      { date: date }
      (merge current-metrics {
        commits-logged: new-commit-count,
        average-latency: new-avg-latency
      })
    )
  )
)

;; Update team idea count
(define-private (update-team-idea-count (team-id uint))
  (let
    (
      (current-metrics (unwrap! (map-get? team-metrics { team-id: team-id }) false))
    )
    (map-set team-metrics
      { team-id: team-id }
      (merge current-metrics {
        total-ideas: (+ (get total-ideas current-metrics) u1)
      })
    )
  )
)

;; Update team latency metrics
(define-private (update-team-latency (team-id uint) (latency uint))
  (let
    (
      (current-metrics (unwrap! (map-get? team-metrics { team-id: team-id }) false))
      (new-completed (+ (get completed-ideas current-metrics) u1))
      (new-avg (/ (+ (* (get average-latency current-metrics) (get completed-ideas current-metrics)) latency) new-completed))
    )
    (map-set team-metrics
      { team-id: team-id }
      (merge current-metrics {
        completed-ideas: new-completed,
        average-latency: new-avg
      })
    )
  )
)

