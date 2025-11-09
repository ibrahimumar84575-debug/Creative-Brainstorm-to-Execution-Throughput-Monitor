;; title: perfectionism-throttle-controller
;; version: 1.0.0
;; summary: Detects when polish blocks any shipping at all
;; description: Monitors development cycles to identify when perfectionism becomes
;;              counterproductive, flagging situations where excessive refinement prevents delivery.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-invalid-state (err u205))

;; Perfectionism thresholds
(define-constant min-shipping-frequency u10) ;; blocks between ships
(define-constant max-polish-iterations u20) ;; max iterations before alert
(define-constant velocity-alert-threshold u30) ;; blocks without ship = alert

;; data vars
(define-data-var project-counter uint u0)
(define-data-var total-projects uint u0)
(define-data-var total-alerts-triggered uint u0)
(define-data-var global-shipping-velocity uint u0)

;; data maps
;; Project tracking - monitors each development project
(define-map projects
  { project-id: uint }
  {
    owner: principal,
    name: (string-ascii 256),
    created-at: uint,
    last-commit-at: uint,
    last-ship-at: (optional uint),
    commit-count: uint,
    ship-count: uint,
    polish-iterations: uint,
    status: (string-ascii 20),
    velocity-score: uint
  }
)

;; Commit history - tracks individual commits
(define-map commit-history
  { project-id: uint, commit-number: uint }
  {
    committed-at: uint,
    commit-type: (string-ascii 20),
    description: (string-ascii 256)
  }
)

;; Shipping events - logs each ship/release
(define-map shipping-events
  { project-id: uint, ship-number: uint }
  {
    shipped-at: uint,
    commits-since-last-ship: uint,
    time-since-last-ship: uint
  }
)

;; Perfectionism alerts - flags when thresholds are exceeded
(define-map perfectionism-alerts
  { project-id: uint, alert-id: uint }
  {
    triggered-at: uint,
    alert-type: (string-ascii 50),
    severity: (string-ascii 10),
    commits-without-ship: uint,
    blocks-without-ship: uint,
    resolved: bool
  }
)

;; Project collaborators
(define-map project-collaborators
  { project-id: uint, collaborator: principal }
  { role: (string-ascii 20), added-at: uint }
)

;; Velocity metrics - tracks shipping cadence
(define-map velocity-metrics
  { project-id: uint }
  {
    average-commits-per-ship: uint,
    average-time-between-ships: uint,
    total-polish-time: uint,
    efficiency-score: uint
  }
)

;; Alert counters per project
(define-map project-alert-counts
  { project-id: uint }
  { total-alerts: uint, active-alerts: uint }
)

;; public functions

;; Register a new development project
(define-public (register-project (name (string-ascii 256)))
  (let
    (
      (project-id (+ (var-get project-counter) u1))
      (current-height stacks-block-height)
    )
    ;; Validate name is not empty
    (asserts! (> (len name) u0) err-invalid-input)
    
    ;; Create the project
    (map-set projects
      { project-id: project-id }
      {
        owner: tx-sender,
        name: name,
        created-at: current-height,
        last-commit-at: current-height,
        last-ship-at: none,
        commit-count: u0,
        ship-count: u0,
        polish-iterations: u0,
        status: "active",
        velocity-score: u100
      }
    )
    
    ;; Initialize velocity metrics
    (map-set velocity-metrics
      { project-id: project-id }
      {
        average-commits-per-ship: u0,
        average-time-between-ships: u0,
        total-polish-time: u0,
        efficiency-score: u100
      }
    )
    
    ;; Initialize alert counter
    (map-set project-alert-counts
      { project-id: project-id }
      { total-alerts: u0, active-alerts: u0 }
    )
    
    ;; Add owner as collaborator
    (map-set project-collaborators
      { project-id: project-id, collaborator: tx-sender }
      { role: "owner", added-at: current-height }
    )
    
    ;; Update counters
    (var-set project-counter project-id)
    (var-set total-projects (+ (var-get total-projects) u1))
    
    (ok project-id)
  )
)

;; Log a commit to a project
(define-public (log-commit (project-id uint) (commit-type (string-ascii 20)) (description (string-ascii 256)))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (current-height stacks-block-height)
      (new-commit-count (+ (get commit-count project) u1))
      (new-polish-count (if (is-eq commit-type "polish") 
        (+ (get polish-iterations project) u1)
        (get polish-iterations project)
      ))
    )
    ;; Ensure caller is authorized
    (asserts! (or 
      (is-eq tx-sender (get owner project))
      (is-collaborator project-id tx-sender)
    ) err-unauthorized)
    
    ;; Log the commit
    (map-set commit-history
      { project-id: project-id, commit-number: new-commit-count }
      {
        committed-at: current-height,
        commit-type: commit-type,
        description: description
      }
    )
    
    ;; Update project
    (map-set projects
      { project-id: project-id }
      (merge project {
        last-commit-at: current-height,
        commit-count: new-commit-count,
        polish-iterations: new-polish-count
      })
    )
    
    ;; Check for perfectionism alerts
    (check-and-trigger-alerts project-id)
    
    (ok new-commit-count)
  )
)

;; Log a shipping event
(define-public (log-ship (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (current-height stacks-block-height)
      (new-ship-count (+ (get ship-count project) u1))
      (commits-since-last (get commit-count project))
      (time-since-last (match (get last-ship-at project)
        last-ship (- current-height last-ship)
        (- current-height (get created-at project))
      ))
    )
    ;; Ensure caller is authorized
    (asserts! (or 
      (is-eq tx-sender (get owner project))
      (is-collaborator project-id tx-sender)
    ) err-unauthorized)
    
    ;; Log the shipping event
    (map-set shipping-events
      { project-id: project-id, ship-number: new-ship-count }
      {
        shipped-at: current-height,
        commits-since-last-ship: commits-since-last,
        time-since-last-ship: time-since-last
      }
    )
    
    ;; Update project - reset polish counter
    (map-set projects
      { project-id: project-id }
      (merge project {
        last-ship-at: (some current-height),
        ship-count: new-ship-count,
        polish-iterations: u0,
        velocity-score: (calculate-velocity-score project-id time-since-last)
      })
    )
    
    ;; Update velocity metrics
    (update-velocity-metrics project-id commits-since-last time-since-last)
    
    ;; Resolve active alerts
    (resolve-active-alerts project-id)
    
    (ok new-ship-count)
  )
)

;; Add a collaborator to a project
(define-public (add-collaborator (project-id uint) (collaborator principal) (role (string-ascii 20)))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    ;; Ensure caller is the owner
    (asserts! (is-eq tx-sender (get owner project)) err-unauthorized)
    
    ;; Add collaborator
    (map-set project-collaborators
      { project-id: project-id, collaborator: collaborator }
      { role: role, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

;; Manually trigger a perfectionism check
(define-public (trigger-perfectionism-check (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    ;; Ensure caller is authorized
    (asserts! (or 
      (is-eq tx-sender (get owner project))
      (is-collaborator project-id tx-sender)
    ) err-unauthorized)
    
    ;; Run the check
    (ok (check-and-trigger-alerts project-id))
  )
)

;; Resolve an alert
(define-public (resolve-alert (project-id uint) (alert-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (alert (unwrap! (map-get? perfectionism-alerts { project-id: project-id, alert-id: alert-id }) err-not-found))
    )
    ;; Ensure caller is authorized
    (asserts! (or 
      (is-eq tx-sender (get owner project))
      (is-collaborator project-id tx-sender)
    ) err-unauthorized)
    
    ;; Ensure not already resolved
    (asserts! (not (get resolved alert)) err-invalid-state)
    
    ;; Mark as resolved
    (map-set perfectionism-alerts
      { project-id: project-id, alert-id: alert-id }
      (merge alert { resolved: true })
    )
    
    ;; Update active alert count
    (let
      (
        (alert-counts (unwrap! (map-get? project-alert-counts { project-id: project-id }) err-not-found))
      )
      (map-set project-alert-counts
        { project-id: project-id }
        (merge alert-counts {
          active-alerts: (if (> (get active-alerts alert-counts) u0)
            (- (get active-alerts alert-counts) u1)
            u0
          )
        })
      )
    )
    
    (ok true)
  )
)

;; read only functions

;; Get project details
(define-read-only (get-project (project-id uint))
  (ok (map-get? projects { project-id: project-id }))
)

;; Get velocity metrics
(define-read-only (get-velocity-metrics (project-id uint))
  (ok (map-get? velocity-metrics { project-id: project-id }))
)

;; Get active alerts for a project
(define-read-only (get-alert-counts (project-id uint))
  (ok (map-get? project-alert-counts { project-id: project-id }))
)

;; Get specific alert details
(define-read-only (get-alert (project-id uint) (alert-id uint))
  (ok (map-get? perfectionism-alerts { project-id: project-id, alert-id: alert-id }))
)

;; Get shipping event details
(define-read-only (get-shipping-event (project-id uint) (ship-number uint))
  (ok (map-get? shipping-events { project-id: project-id, ship-number: ship-number }))
)

;; Check if principal is a collaborator
(define-read-only (is-collaborator-check (project-id uint) (collaborator principal))
  (ok (is-some (map-get? project-collaborators { project-id: project-id, collaborator: collaborator })))
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-projects: (var-get total-projects),
    total-alerts-triggered: (var-get total-alerts-triggered),
    global-shipping-velocity: (var-get global-shipping-velocity)
  })
)

;; private functions

;; Check if a principal is a collaborator
(define-private (is-collaborator (project-id uint) (collaborator principal))
  (is-some (map-get? project-collaborators { project-id: project-id, collaborator: collaborator }))
)

;; Check and trigger perfectionism alerts
(define-private (check-and-trigger-alerts (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) false))
      (current-height stacks-block-height)
      (blocks-since-ship (match (get last-ship-at project)
        last-ship (- current-height last-ship)
        (- current-height (get created-at project))
      ))
      (alert-counts (unwrap! (map-get? project-alert-counts { project-id: project-id }) false))
    )
    ;; Check polish iteration threshold
    (if (>= (get polish-iterations project) max-polish-iterations)
      (trigger-alert project-id "excessive-polish" "high" (get commit-count project) blocks-since-ship)
      true
    )
    
    ;; Check velocity threshold
    (if (>= blocks-since-ship velocity-alert-threshold)
      (trigger-alert project-id "stalled-shipping" "critical" (get commit-count project) blocks-since-ship)
      true
    )
  )
)

;; Trigger a perfectionism alert
(define-private (trigger-alert 
  (project-id uint) 
  (alert-type (string-ascii 50)) 
  (severity (string-ascii 10))
  (commits uint)
  (blocks uint)
)
  (let
    (
      (alert-counts (unwrap! (map-get? project-alert-counts { project-id: project-id }) false))
      (new-alert-id (+ (get total-alerts alert-counts) u1))
    )
    ;; Create the alert
    (map-set perfectionism-alerts
      { project-id: project-id, alert-id: new-alert-id }
      {
        triggered-at: stacks-block-height,
        alert-type: alert-type,
        severity: severity,
        commits-without-ship: commits,
        blocks-without-ship: blocks,
        resolved: false
      }
    )
    
    ;; Update alert counts
    (map-set project-alert-counts
      { project-id: project-id }
      {
        total-alerts: new-alert-id,
        active-alerts: (+ (get active-alerts alert-counts) u1)
      }
    )
    
    ;; Update global counter
    (var-set total-alerts-triggered (+ (var-get total-alerts-triggered) u1))
    
    true
  )
)

;; Calculate velocity score
(define-private (calculate-velocity-score (project-id uint) (time-since-last uint))
  (if (<= time-since-last min-shipping-frequency)
    u100
    (if (<= time-since-last velocity-alert-threshold)
      u50
      u10
    )
  )
)

;; Update velocity metrics after shipping
(define-private (update-velocity-metrics (project-id uint) (commits uint) (time-elapsed uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) false))
      (current-metrics (unwrap! (map-get? velocity-metrics { project-id: project-id }) false))
      (ship-count (get ship-count project))
      (new-avg-commits (if (> ship-count u0)
        (/ (+ (* (get average-commits-per-ship current-metrics) (- ship-count u1)) commits) ship-count)
        commits
      ))
      (new-avg-time (if (> ship-count u0)
        (/ (+ (* (get average-time-between-ships current-metrics) (- ship-count u1)) time-elapsed) ship-count)
        time-elapsed
      ))
    )
    (map-set velocity-metrics
      { project-id: project-id }
      (merge current-metrics {
        average-commits-per-ship: new-avg-commits,
        average-time-between-ships: new-avg-time,
        total-polish-time: (+ (get total-polish-time current-metrics) time-elapsed)
      })
    )
  )
)

;; Resolve all active alerts for a project
(define-private (resolve-active-alerts (project-id uint))
  (let
    (
      (alert-counts (unwrap! (map-get? project-alert-counts { project-id: project-id }) false))
    )
    ;; Reset active alert count to 0
    (map-set project-alert-counts
      { project-id: project-id }
      (merge alert-counts { active-alerts: u0 })
    )
  )
)

