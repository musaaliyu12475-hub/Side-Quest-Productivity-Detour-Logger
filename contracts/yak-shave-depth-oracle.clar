;; title: yak-shave-depth-oracle
;; version: 1.0.0
;; summary: Estimates how many nested tasks you'll discover before touching the original ticket
;; description: Tracks task depth recursion and provides insights into scope creep patterns

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-task-not-found (err u101))
(define-constant err-invalid-depth (err u102))
(define-constant err-task-exists (err u103))
(define-constant err-unauthorized (err u104))

;; Maximum allowed depth before warning
(define-constant max-recommended-depth u10)

;; data vars
;;
(define-data-var total-tasks uint u0)
(define-data-var average-depth uint u0)
(define-data-var highest-depth-recorded uint u0)
(define-data-var total-depth-sum uint u0)

;; data maps
;;
;; Store task information
(define-map tasks
  { task-id: uint }
  {
    creator: principal,
    original-estimate: uint,
    actual-depth: uint,
    nested-tasks: uint,
    status: (string-ascii 20),
    created-at: uint,
    completed-at: uint
  }
)

;; Track user statistics
(define-map user-stats
  { user: principal }
  {
    total-tasks: uint,
    average-depth: uint,
    total-nested: uint,
    highest-depth: uint
  }
)

;; Map task IDs to nested task counts at each level
(define-map task-depth-breakdown
  { task-id: uint, depth-level: uint }
  { count: uint }
)

;; public functions
;;

;; Create a new task with initial depth estimate
(define-public (create-task (estimated-depth uint))
  (let
    (
      (task-id (+ (var-get total-tasks) u1))
      (current-time stacks-block-height)
    )
    (asserts! (> estimated-depth u0) err-invalid-depth)
    (map-set tasks
      { task-id: task-id }
      {
        creator: tx-sender,
        original-estimate: estimated-depth,
        actual-depth: u0,
        nested-tasks: u0,
        status: "active",
        created-at: current-time,
        completed-at: u0
      }
    )
    (var-set total-tasks task-id)
    (ok task-id)
  )
)

;; Record a nested task discovery
(define-public (record-nested-task (task-id uint) (depth-level uint))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) err-task-not-found))
      (current-nested (get nested-tasks task))
      (current-depth (get actual-depth task))
      (new-depth (if (> depth-level current-depth) depth-level current-depth))
    )
    (asserts! (is-eq (get creator task) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status task) "active") err-task-not-found)
    
    ;; Update task with new nested count and depth
    (map-set tasks
      { task-id: task-id }
      (merge task {
        nested-tasks: (+ current-nested u1),
        actual-depth: new-depth
      })
    )
    
    ;; Update depth breakdown
    (let
      (
        (current-breakdown (default-to { count: u0 } 
          (map-get? task-depth-breakdown { task-id: task-id, depth-level: depth-level })))
      )
      (map-set task-depth-breakdown
        { task-id: task-id, depth-level: depth-level }
        { count: (+ (get count current-breakdown) u1) }
      )
    )
    
    ;; Update global highest depth if needed
    (if (> new-depth (var-get highest-depth-recorded))
      (var-set highest-depth-recorded new-depth)
      false
    )
    
    (ok true)
  )
)

;; Complete a task and finalize statistics
(define-public (complete-task (task-id uint))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) err-task-not-found))
      (current-time stacks-block-height)
      (user tx-sender)
    )
    (asserts! (is-eq (get creator task) user) err-unauthorized)
    (asserts! (is-eq (get status task) "active") err-task-not-found)
    
    ;; Mark task as completed
    (map-set tasks
      { task-id: task-id }
      (merge task {
        status: "completed",
        completed-at: current-time
      })
    )
    
    ;; Update user statistics
    (let
      (
        (user-data (default-to 
          { total-tasks: u0, average-depth: u0, total-nested: u0, highest-depth: u0 }
          (map-get? user-stats { user: user })))
        (new-total-tasks (+ (get total-tasks user-data) u1))
        (new-total-nested (+ (get total-nested user-data) (get nested-tasks task)))
        (new-highest (if (> (get actual-depth task) (get highest-depth user-data))
                       (get actual-depth task)
                       (get highest-depth user-data)))
      )
      (map-set user-stats
        { user: user }
        {
          total-tasks: new-total-tasks,
          average-depth: (/ new-total-nested new-total-tasks),
          total-nested: new-total-nested,
          highest-depth: new-highest
        }
      )
    )
    
    ;; Update global statistics
    (var-set total-depth-sum (+ (var-get total-depth-sum) (get actual-depth task)))
    (var-set average-depth (/ (var-get total-depth-sum) (var-get total-tasks)))
    
    (ok true)
  )
)

;; read only functions
;;

;; Get task information
(define-read-only (get-task (task-id uint))
  (ok (map-get? tasks { task-id: task-id }))
)

;; Get user statistics
(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-stats { user: user }))
)

;; Get depth breakdown for a task
(define-read-only (get-depth-breakdown (task-id uint) (depth-level uint))
  (ok (map-get? task-depth-breakdown { task-id: task-id, depth-level: depth-level }))
)

;; Calculate prediction accuracy for a task
(define-read-only (calculate-accuracy (task-id uint))
  (match (map-get? tasks { task-id: task-id })
    task-data
      (let
        (
          (estimate (get original-estimate task-data))
          (actual (get actual-depth task-data))
          (difference (if (> actual estimate) (- actual estimate) (- estimate actual)))
        )
        (ok {
          estimated: estimate,
          actual: actual,
          difference: difference,
          over-estimated: (< actual estimate)
        })
      )
    err-task-not-found
  )
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-tasks: (var-get total-tasks),
    average-depth: (var-get average-depth),
    highest-depth: (var-get highest-depth-recorded),
    total-depth-sum: (var-get total-depth-sum)
  })
)

;; Check if depth exceeds recommendation
(define-read-only (is-depth-excessive (depth uint))
  (ok (> depth max-recommended-depth))
)

;; Get current total tasks
(define-read-only (get-total-tasks)
  (ok (var-get total-tasks))
)
