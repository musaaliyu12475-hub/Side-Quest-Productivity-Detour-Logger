;; title: tab-explosion-rate-limiter
;; version: 1.0.0
;; summary: Throttles the creation of new browser tabs per rabbit hole entered
;; description: Monitors and controls tab creation rates during development sessions

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-session-not-found (err u201))
(define-constant err-invalid-limit (err u202))
(define-constant err-limit-exceeded (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-session-ended (err u205))

;; Default tab limits
(define-constant default-tab-limit u25)
(define-constant warning-threshold u15)
(define-constant critical-threshold u20)

;; data vars
;;
(define-data-var total-sessions uint u0)
(define-data-var total-tabs-created uint u0)
(define-data-var global-average-tabs uint u0)
(define-data-var highest-tab-count uint u0)

;; data maps
;;
;; Track development sessions
(define-map sessions
  { session-id: uint }
  {
    user: principal,
    tab-count: uint,
    rabbit-hole-count: uint,
    tab-limit: uint,
    status: (string-ascii 20),
    started-at: uint,
    ended-at: uint
  }
)

;; Track rabbit holes within sessions
(define-map rabbit-holes
  { session-id: uint, hole-id: uint }
  {
    tabs-opened: uint,
    depth: uint,
    topic: (string-ascii 100),
    entered-at: uint
  }
)

;; User preferences and statistics
(define-map user-settings
  { user: principal }
  {
    custom-tab-limit: uint,
    total-sessions: uint,
    total-tabs: uint,
    average-tabs-per-session: uint,
    warnings-triggered: uint
  }
)

;; Track tab creation events with timestamps
(define-map tab-events
  { session-id: uint, tab-number: uint }
  {
    created-at: uint,
    rabbit-hole-id: uint,
    is-throttled: bool
  }
)

;; public functions
;;

;; Start a new development session
(define-public (start-session (custom-limit uint))
  (let
    (
      (session-id (+ (var-get total-sessions) u1))
      (limit (if (> custom-limit u0) custom-limit default-tab-limit))
    )
    (map-set sessions
      { session-id: session-id }
      {
        user: tx-sender,
        tab-count: u0,
        rabbit-hole-count: u0,
        tab-limit: limit,
        status: "active",
        started-at: stacks-block-height,
        ended-at: u0
      }
    )
    (var-set total-sessions session-id)
    (ok session-id)
  )
)

;; Enter a new rabbit hole during a session
(define-public (enter-rabbit-hole (session-id uint) (topic (string-ascii 100)))
  (let
    (
      (session (unwrap! (map-get? sessions { session-id: session-id }) err-session-not-found))
      (new-hole-id (+ (get rabbit-hole-count session) u1))
    )
    (asserts! (is-eq (get user session) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status session) "active") err-session-ended)
    
    ;; Create rabbit hole entry
    (map-set rabbit-holes
      { session-id: session-id, hole-id: new-hole-id }
      {
        tabs-opened: u0,
        depth: new-hole-id,
        topic: topic,
        entered-at: stacks-block-height
      }
    )
    
    ;; Update session
    (map-set sessions
      { session-id: session-id }
      (merge session { rabbit-hole-count: new-hole-id })
    )
    
    (ok new-hole-id)
  )
)

;; Open a new tab (with throttling check)
(define-public (open-tab (session-id uint) (rabbit-hole-id uint))
  (let
    (
      (session (unwrap! (map-get? sessions { session-id: session-id }) err-session-not-found))
      (current-tabs (get tab-count session))
      (limit (get tab-limit session))
      (new-count (+ current-tabs u1))
      (should-throttle (>= current-tabs limit))
    )
    (asserts! (is-eq (get user session) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status session) "active") err-session-ended)
    
    ;; Check if limit exceeded
    (if should-throttle
      err-limit-exceeded
      (begin
        ;; Update session tab count
        (map-set sessions
          { session-id: session-id }
          (merge session { tab-count: new-count })
        )
        
        ;; Record tab event
        (map-set tab-events
          { session-id: session-id, tab-number: new-count }
          {
            created-at: stacks-block-height,
            rabbit-hole-id: rabbit-hole-id,
            is-throttled: false
          }
        )
        
        ;; Update rabbit hole tab count
        (match (map-get? rabbit-holes { session-id: session-id, hole-id: rabbit-hole-id })
          hole
            (map-set rabbit-holes
              { session-id: session-id, hole-id: rabbit-hole-id }
              (merge hole { tabs-opened: (+ (get tabs-opened hole) u1) })
            )
          false
        )
        
        ;; Update global stats
        (var-set total-tabs-created (+ (var-get total-tabs-created) u1))
        (if (> new-count (var-get highest-tab-count))
          (var-set highest-tab-count new-count)
          false
        )
        
        (ok {
          tab-number: new-count,
          warning-level: (get-warning-level new-count limit)
        })
      )
    )
  )
)

;; End a session and finalize statistics
(define-public (end-session (session-id uint))
  (let
    (
      (session (unwrap! (map-get? sessions { session-id: session-id }) err-session-not-found))
      (user tx-sender)
    )
    (asserts! (is-eq (get user session) user) err-unauthorized)
    (asserts! (is-eq (get status session) "active") err-session-ended)
    
    ;; Update session status
    (map-set sessions
      { session-id: session-id }
      (merge session {
        status: "completed",
        ended-at: stacks-block-height
      })
    )
    
    ;; Update user statistics
    (let
      (
        (user-data (default-to
          { custom-tab-limit: default-tab-limit, total-sessions: u0, total-tabs: u0, 
            average-tabs-per-session: u0, warnings-triggered: u0 }
          (map-get? user-settings { user: user })))
        (new-total-sessions (+ (get total-sessions user-data) u1))
        (new-total-tabs (+ (get total-tabs user-data) (get tab-count session)))
      )
      (map-set user-settings
        { user: user }
        (merge user-data {
          total-sessions: new-total-sessions,
          total-tabs: new-total-tabs,
          average-tabs-per-session: (/ new-total-tabs new-total-sessions)
        })
      )
    )
    
    ;; Update global average
    (var-set global-average-tabs 
      (/ (var-get total-tabs-created) (var-get total-sessions)))
    
    (ok true)
  )
)

;; Update user's custom tab limit
(define-public (set-tab-limit (new-limit uint))
  (let
    (
      (user-data (default-to
        { custom-tab-limit: default-tab-limit, total-sessions: u0, total-tabs: u0,
          average-tabs-per-session: u0, warnings-triggered: u0 }
        (map-get? user-settings { user: tx-sender })))
    )
    (asserts! (> new-limit u0) err-invalid-limit)
    (map-set user-settings
      { user: tx-sender }
      (merge user-data { custom-tab-limit: new-limit })
    )
    (ok true)
  )
)

;; read only functions
;;

;; Get session information
(define-read-only (get-session (session-id uint))
  (ok (map-get? sessions { session-id: session-id }))
)

;; Get rabbit hole information
(define-read-only (get-rabbit-hole (session-id uint) (hole-id uint))
  (ok (map-get? rabbit-holes { session-id: session-id, hole-id: hole-id }))
)

;; Get user settings and statistics
(define-read-only (get-user-settings (user principal))
  (ok (map-get? user-settings { user: user }))
)

;; Get tab event details
(define-read-only (get-tab-event (session-id uint) (tab-number uint))
  (ok (map-get? tab-events { session-id: session-id, tab-number: tab-number }))
)

;; Get warning level based on current tab count
(define-read-only (get-warning-level (current-tabs uint) (limit uint))
  (if (>= current-tabs limit)
    "critical"
    (if (>= current-tabs critical-threshold)
      "high"
      (if (>= current-tabs warning-threshold)
        "medium"
        "normal"
      )
    )
  )
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-sessions: (var-get total-sessions),
    total-tabs: (var-get total-tabs-created),
    average-tabs: (var-get global-average-tabs),
    highest-count: (var-get highest-tab-count)
  })
)

;; Check if session can open more tabs
(define-read-only (can-open-tab (session-id uint))
  (match (map-get? sessions { session-id: session-id })
    session
      (ok (< (get tab-count session) (get tab-limit session)))
    err-session-not-found
  )
)

;; Get remaining tab capacity
(define-read-only (get-remaining-capacity (session-id uint))
  (match (map-get? sessions { session-id: session-id })
    session
      (ok (- (get tab-limit session) (get tab-count session)))
    err-session-not-found
  )
)
