;; title: deadline-dilution-index
;; version: 1.0.0
;; summary: Quantifies how deadlines weaken with each additional 'quick improvement'
;; description: Measures timeline erosion as feature scope expands during development

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-project-not-found (err u301))
(define-constant err-invalid-deadline (err u302))
(define-constant err-unauthorized (err u303))
(define-constant err-project-completed (err u304))
(define-constant err-invalid-improvement (err u305))

;; Dilution severity thresholds
(define-constant low-dilution-threshold u10)
(define-constant medium-dilution-threshold u25)
(define-constant high-dilution-threshold u50)

;; data vars
;;
(define-data-var total-projects uint u0)
(define-data-var total-improvements uint u0)
(define-data-var average-dilution-rate uint u0)
(define-data-var highest-dilution uint u0)

;; data maps
;;
;; Track project deadlines and scope changes
(define-map projects
  { project-id: uint }
  {
    owner: principal,
    original-deadline: uint,
    current-deadline: uint,
    improvements-count: uint,
    total-delay: uint,
    dilution-index: uint,
    status: (string-ascii 20),
    created-at: uint,
    completed-at: uint
  }
)

;; Track individual improvements/scope changes
(define-map improvements
  { project-id: uint, improvement-id: uint }
  {
    description: (string-ascii 200),
    estimated-time: uint,
    actual-time: uint,
    deadline-impact: uint,
    added-at: uint,
    completed: bool
  }
)

;; User deadline performance statistics
(define-map user-performance
  { user: principal }
  {
    total-projects: uint,
    completed-projects: uint,
    total-improvements: uint,
    average-dilution: uint,
    on-time-deliveries: uint,
    delayed-deliveries: uint
  }
)

;; Track deadline extensions
(define-map deadline-extensions
  { project-id: uint, extension-number: uint }
  {
    previous-deadline: uint,
    new-deadline: uint,
    reason: (string-ascii 200),
    extended-at: uint
  }
)

;; public functions
;;

;; Create a new project with initial deadline
(define-public (create-project (deadline-blocks uint))
  (let
    (
      (project-id (+ (var-get total-projects) u1))
      (current-block stacks-block-height)
      (deadline (+ current-block deadline-blocks))
    )
    (asserts! (> deadline-blocks u0) err-invalid-deadline)
    
    (map-set projects
      { project-id: project-id }
      {
        owner: tx-sender,
        original-deadline: deadline,
        current-deadline: deadline,
        improvements-count: u0,
        total-delay: u0,
        dilution-index: u0,
        status: "active",
        created-at: current-block,
        completed-at: u0
      }
    )
    
    (var-set total-projects project-id)
    (ok project-id)
  )
)

;; Add a 'quick improvement' to the project
(define-public (add-improvement 
  (project-id uint) 
  (description (string-ascii 200)) 
  (estimated-blocks uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (improvement-id (+ (get improvements-count project) u1))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status project) "active") err-project-completed)
    (asserts! (> estimated-blocks u0) err-invalid-improvement)
    
    ;; Create improvement record
    (map-set improvements
      { project-id: project-id, improvement-id: improvement-id }
      {
        description: description,
        estimated-time: estimated-blocks,
        actual-time: u0,
        deadline-impact: u0,
        added-at: stacks-block-height,
        completed: false
      }
    )
    
    ;; Update project
    (let
      (
        (new-deadline (+ (get current-deadline project) estimated-blocks))
        (new-delay (+ (get total-delay project) estimated-blocks))
        (deadline-diff (- new-deadline (get original-deadline project)))
        (original-duration (- (get original-deadline project) (get created-at project)))
        (dilution (if (> original-duration u0)
                    (/ (* deadline-diff u100) original-duration)
                    u0))
      )
      (map-set projects
        { project-id: project-id }
        (merge project {
          improvements-count: improvement-id,
          current-deadline: new-deadline,
          total-delay: new-delay,
          dilution-index: dilution
        })
      )
      
      ;; Update global stats
      (var-set total-improvements (+ (var-get total-improvements) u1))
      (if (> dilution (var-get highest-dilution))
        (var-set highest-dilution dilution)
        false
      )
    )
    
    (ok improvement-id)
  )
)

;; Mark an improvement as completed
(define-public (complete-improvement 
  (project-id uint) 
  (improvement-id uint) 
  (actual-blocks uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (improvement (unwrap! 
        (map-get? improvements { project-id: project-id, improvement-id: improvement-id })
        err-invalid-improvement))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-unauthorized)
    (asserts! (not (get completed improvement)) err-invalid-improvement)
    
    ;; Update improvement
    (map-set improvements
      { project-id: project-id, improvement-id: improvement-id }
      (merge improvement {
        actual-time: actual-blocks,
        deadline-impact: (if (> actual-blocks (get estimated-time improvement))
                           (- actual-blocks (get estimated-time improvement))
                           u0),
        completed: true
      })
    )
    
    (ok true)
  )
)

;; Extend project deadline
(define-public (extend-deadline 
  (project-id uint) 
  (additional-blocks uint) 
  (reason (string-ascii 200)))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (extension-count (get improvements-count project))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status project) "active") err-project-completed)
    (asserts! (> additional-blocks u0) err-invalid-deadline)
    
    (let
      (
        (old-deadline (get current-deadline project))
        (new-deadline (+ old-deadline additional-blocks))
      )
      ;; Record extension
      (map-set deadline-extensions
        { project-id: project-id, extension-number: extension-count }
        {
          previous-deadline: old-deadline,
          new-deadline: new-deadline,
          reason: reason,
          extended-at: stacks-block-height
        }
      )
      
      ;; Update project
      (let
        (
          (new-delay (+ (get total-delay project) additional-blocks))
          (deadline-diff (- new-deadline (get original-deadline project)))
          (original-duration (- (get original-deadline project) (get created-at project)))
          (dilution (if (> original-duration u0)
                      (/ (* deadline-diff u100) original-duration)
                      u0))
        )
        (map-set projects
          { project-id: project-id }
          (merge project {
            current-deadline: new-deadline,
            total-delay: new-delay,
            dilution-index: dilution
          })
        )
      )
    )
    
    (ok true)
  )
)

;; Complete project and finalize statistics
(define-public (complete-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-project-not-found))
      (user tx-sender)
    )
    (asserts! (is-eq (get owner project) user) err-unauthorized)
    (asserts! (is-eq (get status project) "active") err-project-completed)
    
    ;; Update project status
    (map-set projects
      { project-id: project-id }
      (merge project {
        status: "completed",
        completed-at: stacks-block-height
      })
    )
    
    ;; Update user performance
    (let
      (
        (user-data (default-to
          { total-projects: u0, completed-projects: u0, total-improvements: u0,
            average-dilution: u0, on-time-deliveries: u0, delayed-deliveries: u0 }
          (map-get? user-performance { user: user })))
        (is-on-time (<= stacks-block-height (get original-deadline project)))
        (new-completed (+ (get completed-projects user-data) u1))
        (new-total-projects (+ (get total-projects user-data) u1))
      )
      (map-set user-performance
        { user: user }
        {
          total-projects: new-total-projects,
          completed-projects: new-completed,
          total-improvements: (+ (get total-improvements user-data) (get improvements-count project)),
          average-dilution: (/ (+ (* (get average-dilution user-data) (get completed-projects user-data)) 
                                  (get dilution-index project)) 
                               new-completed),
          on-time-deliveries: (if is-on-time 
                                (+ (get on-time-deliveries user-data) u1)
                                (get on-time-deliveries user-data)),
          delayed-deliveries: (if is-on-time
                                (get delayed-deliveries user-data)
                                (+ (get delayed-deliveries user-data) u1))
        }
      )
    )
    
    ;; Update global average
    (let
      (
        (total-completed (var-get total-projects))
      )
      (if (> total-completed u0)
        (var-set average-dilution-rate 
          (/ (+ (* (var-get average-dilution-rate) (- total-completed u1))
                (get dilution-index project))
             total-completed))
        false
      )
    )
    
    (ok true)
  )
)

;; read only functions
;;

;; Get project information
(define-read-only (get-project (project-id uint))
  (ok (map-get? projects { project-id: project-id }))
)

;; Get improvement details
(define-read-only (get-improvement (project-id uint) (improvement-id uint))
  (ok (map-get? improvements { project-id: project-id, improvement-id: improvement-id }))
)

;; Get user performance statistics
(define-read-only (get-user-performance (user principal))
  (ok (map-get? user-performance { user: user }))
)

;; Get deadline extension details
(define-read-only (get-extension (project-id uint) (extension-number uint))
  (ok (map-get? deadline-extensions { project-id: project-id, extension-number: extension-number }))
)

;; Calculate dilution severity level
(define-read-only (get-dilution-severity (dilution-index uint))
  (if (>= dilution-index high-dilution-threshold)
    "critical"
    (if (>= dilution-index medium-dilution-threshold)
      "high"
      (if (>= dilution-index low-dilution-threshold)
        "medium"
        "low"
      )
    )
  )
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-projects: (var-get total-projects),
    total-improvements: (var-get total-improvements),
    average-dilution: (var-get average-dilution-rate),
    highest-dilution: (var-get highest-dilution)
  })
)

;; Calculate time remaining until deadline
(define-read-only (get-time-remaining (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project
      (let
        (
          (current-deadline (get current-deadline project))
        )
        (ok (if (> current-deadline stacks-block-height)
              (- current-deadline stacks-block-height)
              u0))
      )
    err-project-not-found
  )
)

;; Check if project is overdue
(define-read-only (is-overdue (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project
      (ok (> stacks-block-height (get current-deadline project)))
    err-project-not-found
  )
)

;; Calculate commitment strength (inverse of dilution)
(define-read-only (get-commitment-strength (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project
      (let
        (
          (dilution (get dilution-index project))
        )
        (ok (if (> dilution u0)
              (/ u10000 (+ dilution u1))
              u10000))
      )
    err-project-not-found
  )
)
