;; watchlist-curation-procrastination-maximizer
;; Manages the infinite scroll through Netflix catalogs that results in rewatching The Office for the 47th time
;; Spends 45 minutes organizing viewing queues, watches nothing, falls asleep to familiar sitcoms

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-INPUT (err u101))
(define-constant ERR-USER-NOT-FOUND (err u102))
(define-constant ERR-INSUFFICIENT-TOKENS (err u103))
(define-constant MAX-STRING-LENGTH u256)
(define-constant PROCRASTINATION-REWARD u10)
(define-constant REWATCH-PENALTY u5)
(define-constant QUEUE-ORGANIZATION-BONUS u15)

;; Data Variables
(define-data-var total-users uint u0)
(define-data-var total-procrastination-sessions uint u0)
(define-data-var total-tokens-distributed uint u0)
(define-data-var contract-active bool true)

;; Data Maps
(define-map users principal {
    procrastination-score: uint,
    tokens-earned: uint,
    total-queue-time: uint,
    total-watch-time: uint,
    rewatch-count: uint,
    favorite-comfort-show: (string-ascii 64),
    last-session-timestamp: uint,
    queue-organizations: uint,
    decision-delay-score: uint,
    familiarity-comfort-score: uint
})

(define-map procrastination-sessions 
    { user: principal, session-id: uint }
    {
        queue-time: uint,
        watch-time: uint,
        activity-type: (string-ascii 32),
        comfort-show-selected: bool,
        tokens-awarded: uint,
        timestamp: uint,
        queue-modifications: uint,
        decision-delay: uint
    }
)

(define-map comfort-shows (string-ascii 64) {
    rewatch-frequency: uint,
    total-users: uint,
    average-comfort-score: uint
})

(define-map achievement-records principal {
    longest-procrastination: uint,
    most-queue-modifications: uint,
    highest-rewatch-streak: uint,
    comfort-show-loyalty: uint,
    procrastination-champion: bool
})

;; Read-only functions
(define-read-only (get-user-profile (user principal))
    (map-get? users user)
)

(define-read-only (get-procrastination-session (user principal) (session-id uint))
    (map-get? procrastination-sessions { user: user, session-id: session-id })
)

(define-read-only (get-comfort-show-stats (show-name (string-ascii 64)))
    (map-get? comfort-shows show-name)
)

(define-read-only (get-user-achievements (user principal))
    (map-get? achievement-records user)
)

(define-read-only (calculate-procrastination-efficiency (user principal))
    (let (
        (user-data (unwrap! (map-get? users user) (err u404)))
        (queue-time (get total-queue-time user-data))
        (watch-time (get total-watch-time user-data))
    )
        (if (is-eq watch-time u0)
            (ok u100)  ;; Perfect procrastination - no actual watching
            (ok (/ (* queue-time u100) (+ queue-time watch-time)))
        )
    )
)

(define-read-only (get-familiarity-score (user principal))
    (let (
        (user-data (unwrap! (map-get? users user) (err u404)))
        (rewatch-count (get rewatch-count user-data))
        (procrastination-score (get procrastination-score user-data))
    )
        (ok (+ rewatch-count (/ procrastination-score u10)))
    )
)

(define-read-only (get-contract-stats)
    {
        total-users: (var-get total-users),
        total-sessions: (var-get total-procrastination-sessions),
        tokens-distributed: (var-get total-tokens-distributed),
        contract-active: (var-get contract-active)
    }
)

;; Public functions
(define-public (initialize-user (comfort-show (string-ascii 64)))
    (let (
        (current-user tx-sender)
        (existing-user (map-get? users current-user))
    )
        (asserts! (is-none existing-user) ERR-NOT-AUTHORIZED)
        (asserts! (<= (len comfort-show) u64) ERR-INVALID-INPUT)
        
        (map-set users current-user {
            procrastination-score: u0,
            tokens-earned: u0,
            total-queue-time: u0,
            total-watch-time: u0,
            rewatch-count: u0,
            favorite-comfort-show: comfort-show,
            last-session-timestamp: stacks-block-height,
            queue-organizations: u0,
            decision-delay-score: u0,
            familiarity-comfort-score: u50
        })
        
        (map-set achievement-records current-user {
            longest-procrastination: u0,
            most-queue-modifications: u0,
            highest-rewatch-streak: u0,
            comfort-show-loyalty: u0,
            procrastination-champion: false
        })
        
        (var-set total-users (+ (var-get total-users) u1))
        (ok "User initialized successfully")
    )
)

(define-public (record-procrastination-session 
    (queue-time uint) 
    (watch-time uint) 
    (activity-type (string-ascii 32))
)
    (let (
        (current-user tx-sender)
        (user-data (unwrap! (map-get? users current-user) ERR-USER-NOT-FOUND))
        (session-id (var-get total-procrastination-sessions))
        (decision-delay (if (> queue-time u30) queue-time u0))
        (comfort-show-selected (is-eq activity-type "rewatch-comfort-show"))
        (queue-modifications (if (is-eq activity-type "queue-reorganization") u5 u1))
        (tokens-to-award (calculate-session-reward queue-time watch-time activity-type))
    )
        (asserts! (var-get contract-active) ERR-NOT-AUTHORIZED)
        (asserts! (<= (len activity-type) u32) ERR-INVALID-INPUT)
        
        ;; Record the session
        (map-set procrastination-sessions 
            { user: current-user, session-id: session-id }
            {
                queue-time: queue-time,
                watch-time: watch-time,
                activity-type: activity-type,
                comfort-show-selected: comfort-show-selected,
                tokens-awarded: tokens-to-award,
                timestamp: stacks-block-height,
                queue-modifications: queue-modifications,
                decision-delay: decision-delay
            }
        )
        
        ;; Update user profile
        (map-set users current-user {
            procrastination-score: (+ (get procrastination-score user-data) queue-time),
            tokens-earned: (+ (get tokens-earned user-data) tokens-to-award),
            total-queue-time: (+ (get total-queue-time user-data) queue-time),
            total-watch-time: (+ (get total-watch-time user-data) watch-time),
            rewatch-count: (if comfort-show-selected 
                             (+ (get rewatch-count user-data) u1) 
                             (get rewatch-count user-data)),
            favorite-comfort-show: (get favorite-comfort-show user-data),
            last-session-timestamp: stacks-block-height,
            queue-organizations: (+ (get queue-organizations user-data) queue-modifications),
            decision-delay-score: (+ (get decision-delay-score user-data) decision-delay),
            familiarity-comfort-score: (update-familiarity-score user-data comfort-show-selected)
        })
        
        ;; Update global stats
        (var-set total-procrastination-sessions (+ session-id u1))
        (var-set total-tokens-distributed (+ (var-get total-tokens-distributed) tokens-to-award))
        
        ;; Update achievements
        (unwrap-panic (update-achievements current-user queue-time queue-modifications))
        
        (ok tokens-to-award)
    )
)

(define-public (organize-queue (modifications uint))
    (let (
        (current-user tx-sender)
        (user-data (unwrap! (map-get? users current-user) ERR-USER-NOT-FOUND))
        (bonus-tokens (* modifications QUEUE-ORGANIZATION-BONUS))
    )
        (asserts! (var-get contract-active) ERR-NOT-AUTHORIZED)
        (asserts! (and (> modifications u0) (<= modifications u20)) ERR-INVALID-INPUT)
        
        (map-set users current-user (merge user-data {
            tokens-earned: (+ (get tokens-earned user-data) bonus-tokens),
            queue-organizations: (+ (get queue-organizations user-data) modifications),
            procrastination-score: (+ (get procrastination-score user-data) (* modifications u3))
        }))
        
        (var-set total-tokens-distributed (+ (var-get total-tokens-distributed) bonus-tokens))
        (ok bonus-tokens)
    )
)

(define-public (update-comfort-show (new-show (string-ascii 64)))
    (let (
        (current-user tx-sender)
        (user-data (unwrap! (map-get? users current-user) ERR-USER-NOT-FOUND))
    )
        (asserts! (<= (len new-show) u64) ERR-INVALID-INPUT)
        
        (map-set users current-user (merge user-data {
            favorite-comfort-show: new-show,
            familiarity-comfort-score: u50  ;; Reset comfort score for new show
        }))
        
        (ok "Comfort show updated successfully")
    )
)

;; Private functions
(define-private (calculate-session-reward (queue-time uint) (watch-time uint) (activity-type (string-ascii 32)))
    (let (
        (base-reward PROCRASTINATION-REWARD)
        (queue-bonus (/ queue-time u5))
        (watch-penalty (/ watch-time u10))
        (activity-bonus (if (is-eq activity-type "queue-reorganization") u10 u0))
        (rewatch-penalty (if (is-eq activity-type "rewatch-comfort-show") REWATCH-PENALTY u0))
    )
        (if (>= (+ base-reward queue-bonus activity-bonus) (+ watch-penalty rewatch-penalty))
            (- (+ base-reward queue-bonus activity-bonus) (+ watch-penalty rewatch-penalty))
            u1  ;; Minimum reward
        )
    )
)

(define-private (update-familiarity-score (user-data (tuple (procrastination-score uint) (tokens-earned uint) (total-queue-time uint) (total-watch-time uint) (rewatch-count uint) (favorite-comfort-show (string-ascii 64)) (last-session-timestamp uint) (queue-organizations uint) (decision-delay-score uint) (familiarity-comfort-score uint))) (is-rewatch bool))
    (let (
        (current-score (get familiarity-comfort-score user-data))
        (score-adjustment (if is-rewatch u10 (if (> current-score u10) (- u5) u0)))
    )
        (if is-rewatch
            (+ current-score score-adjustment)
            (if (> current-score u10) (- current-score u5) current-score)
        )
    )
)

(define-private (update-achievements (user principal) (queue-time uint) (modifications uint))
    (let (
        (current-achievements (default-to 
            { longest-procrastination: u0, most-queue-modifications: u0, highest-rewatch-streak: u0, comfort-show-loyalty: u0, procrastination-champion: false }
            (map-get? achievement-records user)
        ))
        (new-longest (if (> queue-time (get longest-procrastination current-achievements)) queue-time (get longest-procrastination current-achievements)))
        (new-most-mods (if (> modifications (get most-queue-modifications current-achievements)) modifications (get most-queue-modifications current-achievements)))
    )
        (map-set achievement-records user (merge current-achievements {
            longest-procrastination: new-longest,
            most-queue-modifications: new-most-mods,
            procrastination-champion: (or (>= new-longest u180) (>= new-most-mods u15))
        }))
        (ok true)
    )
)

;; Admin functions
(define-public (toggle-contract-active)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set contract-active (not (var-get contract-active)))
        (ok (var-get contract-active))
    )
)

