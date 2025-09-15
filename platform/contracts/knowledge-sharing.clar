;; Knowledge Sharing Platform Smart Contract
;; A decentralized platform for sharing and rewarding knowledge

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ARTICLE-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-VOTED (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-INVALID-CATEGORY (err u104))
(define-constant ERR-ARTICLE-LOCKED (err u105))
(define-constant ERR-INVALID-INPUT (err u106))

;; Data Variables
(define-data-var next-article-id uint u1)
(define-data-var platform-fee uint u50) ;; 5% platform fee
(define-data-var min-stake uint u1000000) ;; 1 STX minimum stake

;; Data Maps
(define-map articles
  { article-id: uint }
  {
    author: principal,
    title: (string-ascii 100),
    content-hash: (string-ascii 64),
    category: (string-ascii 20),
    upvotes: uint,
    downvotes: uint,
    reward-pool: uint,
    created-at: uint,
    is-locked: bool
  }
)

(define-map user-profiles
  { user: principal }
  {
    reputation: uint,
    total-articles: uint,
    total-rewards: uint,
    joined-at: uint
  }
)

(define-map article-votes
  { article-id: uint, voter: principal }
  { vote-type: bool } ;; true for upvote, false for downvote
)

(define-map article-rewards
  { article-id: uint, contributor: principal }
  { amount: uint }
)

(define-map categories
  { category: (string-ascii 20) }
  { is-active: bool, article-count: uint }
)

;; Read-only functions
(define-read-only (get-article (article-id uint))
  (map-get? articles { article-id: article-id })
)

(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

(define-read-only (get-article-vote (article-id uint) (voter principal))
  (map-get? article-votes { article-id: article-id, voter: voter })
)

(define-read-only (get-category-info (category (string-ascii 20)))
  (map-get? categories { category: category })
)

(define-read-only (get-platform-stats)
  {
    total-articles: (- (var-get next-article-id) u1),
    platform-fee: (var-get platform-fee),
    min-stake: (var-get min-stake)
  }
)

;; Added input validation functions to fix compiler warnings
(define-private (is-valid-title (title (string-ascii 100)))
  (and (> (len title) u0) (<= (len title) u100))
)

(define-private (is-valid-content-hash (content-hash (string-ascii 64)))
  (and (> (len content-hash) u0) (<= (len content-hash) u64))
)

(define-private (is-valid-article-id (article-id uint))
  (and (> article-id u0) (< article-id (var-get next-article-id)))
)

(define-private (is-valid-category-name (category (string-ascii 20)))
  (and (> (len category) u0) (<= (len category) u20))
)

;; Private functions
(define-private (is-valid-category (category (string-ascii 20)))
  (match (map-get? categories { category: category })
    cat-info (get is-active cat-info)
    false
  )
)

(define-private (update-user-reputation (user principal) (points int))
  (let ((current-profile (default-to 
    { reputation: u0, total-articles: u0, total-rewards: u0, joined-at: block-height }
    (map-get? user-profiles { user: user }))))
    (map-set user-profiles { user: user }
      (merge current-profile {
        reputation: (if (> points 0)
          (+ (get reputation current-profile) (to-uint points))
          (if (>= (get reputation current-profile) (to-uint (- points)))
            (- (get reputation current-profile) (to-uint (- points)))
            u0))
      })
    )
  )
)

;; Public functions
(define-public (create-article (title (string-ascii 100)) 
                              (content-hash (string-ascii 64)) 
                              (category (string-ascii 20)))
  (let ((article-id (var-get next-article-id))
        (author tx-sender)
        ;; Validate all inputs before using them
        (validated-title (begin (asserts! (is-valid-title title) ERR-INVALID-INPUT) title))
        (validated-content-hash (begin (asserts! (is-valid-content-hash content-hash) ERR-INVALID-INPUT) content-hash))
        (validated-category (begin (asserts! (is-valid-category-name category) ERR-INVALID-INPUT) category)))
    
    (asserts! (is-valid-category validated-category) ERR-INVALID-CATEGORY)
    
    ;; Create article
    (map-set articles { article-id: article-id }
      {
        author: author,
        title: validated-title,
        content-hash: validated-content-hash,
        category: validated-category,
        upvotes: u0,
        downvotes: u0,
        reward-pool: u0,
        created-at: block-height,
        is-locked: false
      }
    )
    
    ;; Update user profile
    (let ((current-profile (default-to 
      { reputation: u0, total-articles: u0, total-rewards: u0, joined-at: block-height }
      (map-get? user-profiles { user: author }))))
      (map-set user-profiles { user: author }
        (merge current-profile {
          total-articles: (+ (get total-articles current-profile) u1)
        })
      )
    )
    
    ;; Update category count
    (match (map-get? categories { category: validated-category })
      cat-info (map-set categories { category: validated-category }
        (merge cat-info { article-count: (+ (get article-count cat-info) u1) }))
      (map-set categories { category: validated-category } { is-active: true, article-count: u1 })
    )
    
    ;; Increment next article ID
    (var-set next-article-id (+ article-id u1))
    
    ;; Update reputation
    (update-user-reputation author 10)
    
    (ok article-id)
  )
)

(define-public (vote-article (article-id uint) (is-upvote bool))
  (let ((voter tx-sender)
        ;; Validate article-id and is-upvote inputs
        (validated-article-id (begin (asserts! (is-valid-article-id article-id) ERR-INVALID-INPUT) article-id))
        (validated-is-upvote (begin (asserts! (or (is-eq is-upvote true) (is-eq is-upvote false)) ERR-INVALID-INPUT) is-upvote))
        (article (unwrap! (map-get? articles { article-id: validated-article-id }) ERR-ARTICLE-NOT-FOUND)))
    
    (asserts! (not (get is-locked article)) ERR-ARTICLE-LOCKED)
    (asserts! (is-none (map-get? article-votes { article-id: validated-article-id, voter: voter })) ERR-ALREADY-VOTED)
    
    ;; Record vote
    (map-set article-votes { article-id: validated-article-id, voter: voter }
      { vote-type: validated-is-upvote }
    )
    
    ;; Update article vote counts
    (map-set articles { article-id: validated-article-id }
      (merge article {
        upvotes: (if validated-is-upvote (+ (get upvotes article) u1) (get upvotes article)),
        downvotes: (if validated-is-upvote (get downvotes article) (+ (get downvotes article) u1))
      })
    )
    
    ;; Update author reputation
    (update-user-reputation (get author article) (if validated-is-upvote 5 -2))
    
    (ok true)
  )
)

(define-public (reward-article (article-id uint))
  (let ((contributor tx-sender)
        (reward-amount (var-get min-stake))
        ;; Validate article-id input
        (validated-article-id (begin (asserts! (is-valid-article-id article-id) ERR-INVALID-INPUT) article-id))
        (article (unwrap! (map-get? articles { article-id: validated-article-id }) ERR-ARTICLE-NOT-FOUND)))
    
    (asserts! (not (get is-locked article)) ERR-ARTICLE-LOCKED)
    (asserts! (>= (stx-get-balance contributor) reward-amount) ERR-INSUFFICIENT-BALANCE)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? reward-amount contributor (as-contract tx-sender)))
    
    ;; Calculate platform fee
    (let ((fee (/ (* reward-amount (var-get platform-fee)) u1000))
          (author-reward (- reward-amount fee)))
      
      ;; Transfer reward to author
      (try! (as-contract (stx-transfer? author-reward tx-sender (get author article))))
      
      ;; Update article reward pool
      (map-set articles { article-id: validated-article-id }
        (merge article { reward-pool: (+ (get reward-pool article) reward-amount) })
      )
      
      ;; Record reward
      (map-set article-rewards { article-id: validated-article-id, contributor: contributor }
        { amount: reward-amount }
      )
      
      ;; Update user profiles
      (let ((author-profile (default-to 
        { reputation: u0, total-articles: u0, total-rewards: u0, joined-at: block-height }
        (map-get? user-profiles { user: (get author article) }))))
        (map-set user-profiles { user: (get author article) }
          (merge author-profile {
            total-rewards: (+ (get total-rewards author-profile) author-reward)
          })
        )
      )
      
      ;; Update reputations
      (update-user-reputation (get author article) 20)
      (update-user-reputation contributor 5)
      
      (ok author-reward)
    )
  )
)

(define-public (toggle-category (category (string-ascii 20)) (is-active bool))
  (let (;; Validate category and is-active inputs
        (validated-category (begin (asserts! (is-valid-category-name category) ERR-INVALID-INPUT) category))
        (validated-is-active (begin (asserts! (or (is-eq is-active true) (is-eq is-active false)) ERR-INVALID-INPUT) is-active)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (match (map-get? categories { category: validated-category })
      cat-info (map-set categories { category: validated-category }
        (merge cat-info { is-active: validated-is-active }))
      (map-set categories { category: validated-category } { is-active: validated-is-active, article-count: u0 })
    )
    (ok true)
  )
)

(define-public (lock-article (article-id uint))
  (let (;; Validate article-id input
        (validated-article-id (begin (asserts! (is-valid-article-id article-id) ERR-INVALID-INPUT) article-id))
        (article (unwrap! (map-get? articles { article-id: validated-article-id }) ERR-ARTICLE-NOT-FOUND)))
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) 
                  (is-eq tx-sender (get author article))) ERR-NOT-AUTHORIZED)
    
    (map-set articles { article-id: validated-article-id }
      (merge article { is-locked: true })
    )
    (ok true)
  )
)

(define-public (update-platform-settings (new-fee uint) (new-min-stake uint))
  (let (;; Validate new-min-stake input
        (validated-new-min-stake (begin (asserts! (> new-min-stake u0) ERR-INVALID-INPUT) new-min-stake)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee u200) ERR-NOT-AUTHORIZED) ;; Max 20% fee
    (var-set platform-fee new-fee)
    (var-set min-stake validated-new-min-stake)
    (ok true)
  )
)

;; Initialize default categories
(map-set categories { category: "technology" } { is-active: true, article-count: u0 })
(map-set categories { category: "science" } { is-active: true, article-count: u0 })
(map-set categories { category: "education" } { is-active: true, article-count: u0 })
(map-set categories { category: "business" } { is-active: true, article-count: u0 })
(map-set categories { category: "general" } { is-active: true, article-count: u0 })
