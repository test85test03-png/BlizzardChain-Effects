;; winter-resilience-rewards
;; Token incentives for snow removal, wildlife feeding, and emergency preparedness participation
;; This contract manages community contribution verification system and reward distribution

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-unauthorized (err u401))
(define-constant err-insufficient-balance (err u402))
(define-constant err-invalid-amount (err u403))
(define-constant err-activity-not-found (err u404))
(define-constant err-already-claimed (err u405))
(define-constant err-verification-failed (err u406))
(define-constant err-invalid-participant (err u407))
(define-constant err-reward-expired (err u408))
(define-constant err-minimum-not-met (err u409))

;; Reward amounts (in micro-tokens)
(define-constant snow-removal-reward u1000000) ;; 1 token
(define-constant wildlife-feeding-reward u750000) ;; 0.75 tokens
(define-constant emergency-prep-reward u500000) ;; 0.5 tokens
(define-constant community-challenge-bonus u2000000) ;; 2 tokens
(define-constant seasonal-bonus-multiplier u150) ;; 150% multiplier

;; Activity verification requirements
(define-constant min-verifications-required u2)
(define-constant verification-period u144) ;; ~24 hours
(define-constant activity-claim-period u1008) ;; ~1 week

;; Token supply and distribution
(define-constant total-token-supply u1000000000000) ;; 1 million tokens
(define-constant daily-reward-pool u10000000000) ;; 10,000 tokens per day

;; data vars
(define-data-var total-participants uint u0)
(define-data-var total-activities uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var total-tokens-minted uint u0)
(define-data-var contract-active bool true)
(define-data-var winter-season-active bool true)
(define-data-var daily-reward-pool-remaining uint daily-reward-pool)

;; data maps
;; Participant registry and balances
(define-map participants
  { participant: principal }
  {
    token-balance: uint,
    total-earned: uint,
    activities-completed: uint,
    reputation-score: uint,
    join-date: uint,
    last-activity: uint,
    verified-contributor: bool,
    community-level: uint
  }
)

;; Activity submissions
(define-map activities
  { activity-id: uint }
  {
    participant: principal,
    activity-type: (string-ascii 50),
    description: (string-ascii 200),
    location-x: uint,
    location-y: uint,
    evidence-hash: (string-ascii 64), ;; Hash of photo/video evidence
    timestamp: uint,
    verified: bool,
    verification-count: uint,
    reward-amount: uint,
    claimed: bool,
    claim-deadline: uint,
    verifiers: (list 10 principal)
  }
)

;; Activity verification by community
(define-map verifications
  { verification-id: uint }
  {
    activity-id: uint,
    verifier: principal,
    verified: bool,
    verification-notes: (string-ascii 200),
    timestamp: uint,
    reputation-stake: uint
  }
)

;; Community challenges
(define-map community-challenges
  { challenge-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 300),
    target-metric: uint,
    current-progress: uint,
    reward-pool: uint,
    start-date: uint,
    end-date: uint,
    active: bool,
    participants: (list 100 principal),
    completed: bool
  }
)

;; Seasonal bonuses and multipliers
(define-map seasonal-bonuses
  { season-id: uint }
  {
    season-name: (string-ascii 50),
    start-date: uint,
    end-date: uint,
    multiplier: uint, ;; Percentage multiplier (100 = 1x, 150 = 1.5x)
    bonus-activities: (list 10 (string-ascii 50)),
    active: bool
  }
)

;; Authorized verifiers and admins
(define-map authorized-verifiers
  { verifier: principal }
  {
    authorized: bool,
    verification-power: uint, ;; Weight of their verification (1-5)
    specialization: (string-ascii 100),
    added-at: uint,
    verifications-made: uint
  }
)

;; Reward distribution history
(define-map reward-history
  { distribution-id: uint }
  {
    participant: principal,
    activity-id: uint,
    reward-amount: uint,
    reward-type: (string-ascii 50),
    distribution-timestamp: uint,
    bonus-applied: bool,
    challenge-reward: bool
  }
)

;; Leaderboard tracking
(define-map leaderboard
  { period: uint, rank: uint }
  {
    participant: principal,
    score: uint,
    activities: uint,
    tokens-earned: uint
  }
)

;; public functions

;; Register as a participant
(define-public (register-participant)
  (let (
    (current-block stacks-stacks-block-height)
  )
    (asserts! (is-none (map-get? participants { participant: tx-sender })) err-invalid-participant)
    
    (map-set participants
      { participant: tx-sender }
      {
        token-balance: u0,
        total-earned: u0,
        activities-completed: u0,
        reputation-score: u100, ;; Start with base reputation
        join-date: current-block,
        last-activity: current-block,
        verified-contributor: false,
        community-level: u1
      }
    )
    
    (var-set total-participants (+ (var-get total-participants) u1))
    (ok true)
  )
)

;; Submit an activity for verification
(define-public (submit-activity
    (activity-type (string-ascii 50))
    (description (string-ascii 200))
    (location-x uint) (location-y uint)
    (evidence-hash (string-ascii 64)))
  (let (
    (activity-id (+ (var-get total-activities) u1))
    (current-block stacks-block-height)
    (reward-amount (calculate-reward-amount activity-type))
    (claim-deadline (+ current-block activity-claim-period))
    (participant-data (unwrap! (map-get? participants { participant: tx-sender }) err-invalid-participant))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (> reward-amount u0) err-invalid-amount)
    (asserts! (> (len evidence-hash) u0) err-verification-failed)
    
    (map-set activities
      { activity-id: activity-id }
      {
        participant: tx-sender,
        activity-type: activity-type,
        description: description,
        location-x: location-x,
        location-y: location-y,
        evidence-hash: evidence-hash,
        timestamp: current-block,
        verified: false,
        verification-count: u0,
        reward-amount: reward-amount,
        claimed: false,
        claim-deadline: claim-deadline,
        verifiers: (list)
      }
    )
    
    ;; Update participant last activity
    (map-set participants
      { participant: tx-sender }
      (merge participant-data { last-activity: current-block })
    )
    
    (var-set total-activities activity-id)
    (ok activity-id)
  )
)

;; Verify an activity submission
(define-public (verify-activity (activity-id uint) (verified bool) (notes (string-ascii 200)))
  (let (
    (activity-data (unwrap! (map-get? activities { activity-id: activity-id }) err-activity-not-found))
    (verification-id (+ (var-get total-activities) u10000)) ;; Offset to avoid conflicts
    (current-block stacks-block-height)
    (verifier-data (unwrap! (map-get? authorized-verifiers { verifier: tx-sender }) err-unauthorized))
    (verification-power (get verification-power verifier-data))
  )
    (asserts! (get authorized verifier-data) err-unauthorized)
    (asserts! (not (get verified activity-data)) err-already-claimed)
    (asserts! (< current-block (get claim-deadline activity-data)) err-reward-expired)
    
    ;; Prevent self-verification
    (asserts! (not (is-eq tx-sender (get participant activity-data))) err-unauthorized)
    
    (map-set verifications
      { verification-id: verification-id }
      {
        activity-id: activity-id,
        verifier: tx-sender,
        verified: verified,
        verification-notes: notes,
        timestamp: current-block,
        reputation-stake: verification-power
      }
    )
    
    (let (
      (new-verification-count (+ (get verification-count activity-data) verification-power))
      (updated-verifiers (unwrap! (as-max-len? (append (get verifiers activity-data) tx-sender) u10) err-verification-failed))
    )
      ;; Update activity with new verification
      (map-set activities
        { activity-id: activity-id }
        (merge activity-data {
          verification-count: new-verification-count,
          verifiers: updated-verifiers,
          verified: (>= new-verification-count min-verifications-required)
        })
      )
      
      ;; Update verifier stats
      (map-set authorized-verifiers
        { verifier: tx-sender }
        (merge verifier-data {
          verifications-made: (+ (get verifications-made verifier-data) u1)
        })
      )
    )
    
    (ok verification-id)
  )
)

;; Claim reward for verified activity
(define-public (claim-reward (activity-id uint))
  (let (
    (activity-data (unwrap! (map-get? activities { activity-id: activity-id }) err-activity-not-found))
    (current-block stacks-block-height)
    (participant-data (unwrap! (map-get? participants { participant: (get participant activity-data) }) err-invalid-participant))
    (reward-amount (get reward-amount activity-data))
    (distribution-id (+ (var-get total-rewards-distributed) u1))
  )
    (asserts! (is-eq tx-sender (get participant activity-data)) err-unauthorized)
    (asserts! (get verified activity-data) err-verification-failed)
    (asserts! (not (get claimed activity-data)) err-already-claimed)
    (asserts! (< current-block (get claim-deadline activity-data)) err-reward-expired)
    (asserts! (<= reward-amount (var-get daily-reward-pool-remaining)) err-insufficient-balance)
    
    ;; Apply seasonal bonuses if applicable
    (let (
      (final-reward (apply-seasonal-bonus reward-amount (get activity-type activity-data)))
    )
      ;; Update activity as claimed
      (map-set activities
        { activity-id: activity-id }
        (merge activity-data { claimed: true })
      )
      
      ;; Update participant balance and stats
      (map-set participants
        { participant: tx-sender }
        (merge participant-data {
          token-balance: (+ (get token-balance participant-data) final-reward),
          total-earned: (+ (get total-earned participant-data) final-reward),
          activities-completed: (+ (get activities-completed participant-data) u1),
          reputation-score: (+ (get reputation-score participant-data) u10)
        })
      )
      
      ;; Record reward distribution
      (map-set reward-history
        { distribution-id: distribution-id }
        {
          participant: tx-sender,
          activity-id: activity-id,
          reward-amount: final-reward,
          reward-type: (get activity-type activity-data),
          distribution-timestamp: current-block,
          bonus-applied: (not (is-eq final-reward reward-amount)),
          challenge-reward: false
        }
      )
      
      ;; Update global stats
      (var-set total-rewards-distributed distribution-id)
      (var-set total-tokens-minted (+ (var-get total-tokens-minted) final-reward))
      (var-set daily-reward-pool-remaining (- (var-get daily-reward-pool-remaining) final-reward))
      
      (ok final-reward)
    )
  )
)

;; Create community challenge
(define-public (create-community-challenge
    (title (string-ascii 100))
    (description (string-ascii 300))
    (target-metric uint)
    (reward-pool uint)
    (duration uint))
  (let (
    (challenge-id (+ (var-get total-activities) u5000)) ;; Offset for challenges
    (current-block stacks-block-height)
    (end-date (+ current-block duration))
  )
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    (asserts! (> target-metric u0) err-invalid-amount)
    (asserts! (> reward-pool u0) err-invalid-amount)
    
    (map-set community-challenges
      { challenge-id: challenge-id }
      {
        title: title,
        description: description,
        target-metric: target-metric,
        current-progress: u0,
        reward-pool: reward-pool,
        start-date: current-block,
        end-date: end-date,
        active: true,
        participants: (list),
        completed: false
      }
    )
    
    (ok challenge-id)
  )
)

;; Join community challenge
(define-public (join-challenge (challenge-id uint))
  (let (
    (challenge-data (unwrap! (map-get? community-challenges { challenge-id: challenge-id }) err-activity-not-found))
    (current-block stacks-block-height)
  )
    (asserts! (is-some (map-get? participants { participant: tx-sender })) err-invalid-participant)
    (asserts! (get active challenge-data) err-activity-not-found)
    (asserts! (< current-block (get end-date challenge-data)) err-reward-expired)
    
    (let (
      (updated-participants (unwrap! (as-max-len? (append (get participants challenge-data) tx-sender) u100) err-invalid-participant))
    )
      (map-set community-challenges
        { challenge-id: challenge-id }
        (merge challenge-data { participants: updated-participants })
      )
    )
    
    (ok true)
  )
)

;; Add authorized verifier
(define-public (add-verifier
    (verifier principal)
    (verification-power uint)
    (specialization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= verification-power u5) err-invalid-amount)
    
    (map-set authorized-verifiers
      { verifier: verifier }
      {
        authorized: true,
        verification-power: verification-power,
        specialization: specialization,
        added-at: u0,
        verifications-made: u0
      }
    )
    (ok true)
  )
)

;; Remove verifier authorization
(define-public (remove-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-verifiers
      { verifier: verifier }
      { authorized: false, verification-power: u0, specialization: "", added-at: u0, verifications-made: u0 }
    )
    (ok true)
  )
)

;; Toggle winter season
(define-public (toggle-winter-season)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set winter-season-active (not (var-get winter-season-active)))
    (ok (var-get winter-season-active))
  )
)

;; Emergency pause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-active false)
    (ok true)
  )
)

;; read only functions

;; Get participant information
(define-read-only (get-participant (participant principal))
  (map-get? participants { participant: participant })
)

;; Get activity details
(define-read-only (get-activity (activity-id uint))
  (map-get? activities { activity-id: activity-id })
)

;; Get verification details
(define-read-only (get-verification (verification-id uint))
  (map-get? verifications { verification-id: verification-id })
)

;; Get community challenge
(define-read-only (get-community-challenge (challenge-id uint))
  (map-get? community-challenges { challenge-id: challenge-id })
)

;; Check if verifier is authorized
(define-read-only (is-authorized-verifier (verifier principal))
  (default-to false 
    (get authorized 
      (map-get? authorized-verifiers { verifier: verifier })
    )
  )
)

;; Get contract statistics
(define-read-only (get-reward-stats)
  {
    total-participants: (var-get total-participants),
    total-activities: (var-get total-activities),
    total-rewards-distributed: (var-get total-rewards-distributed),
    total-tokens-minted: (var-get total-tokens-minted),
    contract-active: (var-get contract-active),
    winter-season-active: (var-get winter-season-active),
    daily-pool-remaining: (var-get daily-reward-pool-remaining)
  }
)

;; Get participant leaderboard position
(define-read-only (get-leaderboard-position (period uint) (rank uint))
  (map-get? leaderboard { period: period, rank: rank })
)

;; Calculate potential reward for activity type
(define-read-only (calculate-potential-reward (activity-type (string-ascii 50)))
  (let (
    (base-reward (calculate-reward-amount activity-type))
  )
    {
      base-reward: base-reward,
      seasonal-bonus: (apply-seasonal-bonus base-reward activity-type),
      winter-active: (var-get winter-season-active)
    }
  )
)

;; Check if activity is eligible for rewards
(define-read-only (is-activity-eligible (activity-type (string-ascii 50)))
  (> (calculate-reward-amount activity-type) u0)
)

;; private functions

;; Calculate reward amount based on activity type
(define-private (calculate-reward-amount (activity-type (string-ascii 50)))
  (if (is-eq activity-type "snow-removal")
    snow-removal-reward
    (if (is-eq activity-type "wildlife-feeding")
      wildlife-feeding-reward
      (if (is-eq activity-type "emergency-prep")
        emergency-prep-reward
        u0 ;; Unknown activity type
      )
    )
  )
)

;; Apply seasonal bonus if winter season is active
(define-private (apply-seasonal-bonus (base-amount uint) (activity-type (string-ascii 50)))
  (if (var-get winter-season-active)
    (/ (* base-amount seasonal-bonus-multiplier) u100)
    base-amount
  )
)

;; Calculate reputation score change
(define-private (calculate-reputation-change (activity-type (string-ascii 50)) (verification-success bool))
  (let (
    (base-change (if verification-success u10 u0))
    (activity-multiplier (if (is-eq activity-type "emergency-prep") u2 u1))
  )
    (* base-change activity-multiplier)
  )
)

;; Determine community level based on activities and reputation
(define-private (calculate-community-level (activities-completed uint) (reputation-score uint))
  (let (
    (activity-level (/ activities-completed u10))
    (reputation-level (/ reputation-score u100))
  )
    (+ activity-level reputation-level)
  )
)

