;; wildlife-winter-survival
;; Animal tracking and mortality monitoring during extreme winter weather events
;; This contract manages wildlife rescue operations, feeding stations, and survival tracking

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-invalid-animal (err u202))
(define-constant err-invalid-location (err u203))
(define-constant err-invalid-feeding-station (err u204))
(define-constant err-station-not-found (err u205))
(define-constant err-animal-not-found (err u206))
(define-constant err-rescue-not-found (err u207))
(define-constant err-insufficient-supplies (err u208))
(define-constant err-invalid-species (err u209))

;; Species risk categories
(define-constant high-risk-species (list "deer" "elk" "moose" "bear" "wolf"))
(define-constant medium-risk-species (list "rabbit" "fox" "coyote" "lynx" "bobcat"))
(define-constant low-risk-species (list "squirrel" "chipmunk" "bird" "mouse"))

;; Feeding station capacity limits
(define-constant max-station-capacity u1000) ;; kg of food
(define-constant critical-supply-threshold u100) ;; kg remaining
(define-constant low-supply-threshold u250) ;; kg remaining

;; Time constants
(define-constant mortality-report-validity u72) ;; ~12 hours in blocks
(define-constant feeding-interval u12) ;; ~2 hours in blocks

;; data vars
(define-data-var total-animals uint u0)
(define-data-var total-feeding-stations uint u0)
(define-data-var total-rescue-operations uint u0)
(define-data-var mortality-events uint u0)
(define-data-var contract-active bool true)
(define-data-var winter-season-active bool true)

;; data maps
;; Animal registry and tracking
(define-map animals
  { animal-id: uint }
  {
    species: (string-ascii 50),
    tag-id: (string-ascii 20),
    location-x: uint, ;; GPS coordinates * 1000000 for precision
    location-y: uint,
    age-category: (string-ascii 20),
    health-status: (string-ascii 20),
    last-sighting: uint,
    risk-level: (string-ascii 20),
    tracker-active: bool,
    registered-by: principal
  }
)

;; Feeding stations network
(define-map feeding-stations
  { station-id: uint }
  {
    name: (string-ascii 100),
    location-x: uint,
    location-y: uint,
    station-type: (string-ascii 50),
    capacity: uint, ;; max food capacity in kg
    current-supply: uint, ;; current food in kg
    target-species: (list 10 (string-ascii 50)),
    last-refilled: uint,
    active: bool,
    operator: principal,
    maintenance-needed: bool
  }
)

;; Wildlife rescue operations
(define-map rescue-operations
  { rescue-id: uint }
  {
    animal-id: (option uint),
    species: (string-ascii 50),
    location-x: uint,
    location-y: uint,
    rescue-type: (string-ascii 50),
    priority-level: (string-ascii 20),
    status: (string-ascii 20),
    rescuer: principal,
    timestamp: uint,
    completion-timestamp: (option uint),
    notes: (string-ascii 200)
  }
)

;; Mortality tracking
(define-map mortality-records
  { record-id: uint }
  {
    animal-id: (option uint),
    species: (string-ascii 50),
    location-x: uint,
    location-y: uint,
    cause-of-death: (string-ascii 100),
    weather-conditions: (string-ascii 100),
    reported-by: principal,
    verified: bool,
    timestamp: uint,
    age-category: (string-ascii 20)
  }
)

;; Species population tracking
(define-map species-counts
  { species: (string-ascii 50), region-id: uint }
  {
    population-estimate: uint,
    mortality-count: uint,
    rescue-count: uint,
    last-survey: uint,
    trend: (string-ascii 20) ;; "increasing", "stable", "decreasing"
  }
)

;; Authorized wildlife operators
(define-map wildlife-operators
  { operator: principal }
  {
    authorized: bool,
    specialization: (string-ascii 100),
    certification-level: uint,
    added-at: uint
  }
)

;; Supply donations tracking
(define-map supply-donations
  { donation-id: uint }
  {
    donor: principal,
    station-id: uint,
    supply-type: (string-ascii 50),
    quantity: uint,
    donation-timestamp: uint,
    distributed: bool
  }
)

;; public functions

;; Register a new animal for tracking
(define-public (register-animal
    (species (string-ascii 50))
    (tag-id (string-ascii 20))
    (location-x uint)
    (location-y uint)
    (age-category (string-ascii 20)))
  (let (
    (animal-id (+ (var-get total-animals) u1))
    (current-block stacks-block-height)
    (risk-level (determine-species-risk species))
  )
    (asserts! (is-authorized-wildlife-operator tx-sender) err-unauthorized)
    (asserts! (> (len species) u0) err-invalid-species)
    (asserts! (> (len tag-id) u0) err-invalid-animal)
    
    (map-set animals
      { animal-id: animal-id }
      {
        species: species,
        tag-id: tag-id,
        location-x: location-x,
        location-y: location-y,
        age-category: age-category,
        health-status: "healthy",
        last-sighting: current-block,
        risk-level: risk-level,
        tracker-active: true,
        registered-by: tx-sender
      }
    )
    
    (var-set total-animals animal-id)
    (ok animal-id)
  )
)

;; Create a feeding station
(define-public (create-feeding-station
    (name (string-ascii 100))
    (location-x uint)
    (location-y uint)
    (station-type (string-ascii 50))
    (capacity uint)
    (target-species (list 10 (string-ascii 50))))
  (let (
    (station-id (+ (var-get total-feeding-stations) u1))
    (current-block stacks-block-height)
  )
    (asserts! (is-authorized-wildlife-operator tx-sender) err-unauthorized)
    (asserts! (> capacity u0) err-invalid-feeding-station)
    (asserts! (<= capacity max-station-capacity) err-invalid-feeding-station)
    
    (map-set feeding-stations
      { station-id: station-id }
      {
        name: name,
        location-x: location-x,
        location-y: location-y,
        station-type: station-type,
        capacity: capacity,
        current-supply: u0,
        target-species: target-species,
        last-refilled: current-block,
        active: true,
        operator: tx-sender,
        maintenance-needed: false
      }
    )
    
    (var-set total-feeding-stations station-id)
    (ok station-id)
  )
)

;; Report animal sighting and update location
(define-public (report-sighting
    (animal-id uint)
    (location-x uint)
    (location-y uint)
    (health-status (string-ascii 20)))
  (let (
    (animal-data (unwrap! (map-get? animals { animal-id: animal-id }) err-animal-not-found))
    (current-block stacks-block-height)
  )
    (asserts! (is-authorized-wildlife-operator tx-sender) err-unauthorized)
    (asserts! (get tracker-active animal-data) err-invalid-animal)
    
    (map-set animals
      { animal-id: animal-id }
      (merge animal-data {
        location-x: location-x,
        location-y: location-y,
        health-status: health-status,
        last-sighting: current-block
      })
    )
    
    (ok true)
  )
)

;; Initiate rescue operation
(define-public (initiate-rescue
    (animal-id (option uint))
    (species (string-ascii 50))
    (location-x uint)
    (location-y uint)
    (rescue-type (string-ascii 50))
    (priority-level (string-ascii 20))
    (notes (string-ascii 200)))
  (let (
    (rescue-id (+ (var-get total-rescue-operations) u1))
    (current-block stacks-block-height)
  )
    (asserts! (is-authorized-wildlife-operator tx-sender) err-unauthorized)
    (asserts! (> (len species) u0) err-invalid-species)
    
    (map-set rescue-operations
      { rescue-id: rescue-id }
      {
        animal-id: animal-id,
        species: species,
        location-x: location-x,
        location-y: location-y,
        rescue-type: rescue-type,
        priority-level: priority-level,
        status: "active",
        rescuer: tx-sender,
        timestamp: current-block,
        completion-timestamp: none,
        notes: notes
      }
    )
    
    (var-set total-rescue-operations rescue-id)
    (ok rescue-id)
  )
)

;; Complete rescue operation
(define-public (complete-rescue (rescue-id uint) (outcome-notes (string-ascii 200)))
  (let (
    (rescue-data (unwrap! (map-get? rescue-operations { rescue-id: rescue-id }) err-rescue-not-found))
    (current-block stacks-block-height)
  )
    (asserts! (is-authorized-wildlife-operator tx-sender) err-unauthorized)
    (asserts! (is-eq (get status rescue-data) "active") err-rescue-not-found)
    
    (map-set rescue-operations
      { rescue-id: rescue-id }
      (merge rescue-data {
        status: "completed",
        completion-timestamp: (some current-block),
        notes: outcome-notes
      })
    )
    
    (ok true)
  )
)

;; Report mortality event
(define-public (report-mortality
    (animal-id (option uint))
    (species (string-ascii 50))
    (location-x uint)
    (location-y uint)
    (cause-of-death (string-ascii 100))
    (weather-conditions (string-ascii 100))
    (age-category (string-ascii 20)))
  (let (
    (record-id (+ (var-get mortality-events) u1))
    (current-block stacks-block-height)
  )
    (asserts! (is-authorized-wildlife-operator tx-sender) err-unauthorized)
    (asserts! (> (len species) u0) err-invalid-species)
    
    (map-set mortality-records
      { record-id: record-id }
      {
        animal-id: animal-id,
        species: species,
        location-x: location-x,
        location-y: location-y,
        cause-of-death: cause-of-death,
        weather-conditions: weather-conditions,
        reported-by: tx-sender,
        verified: false,
        timestamp: current-block,
        age-category: age-category
      }
    )
    
    (var-set mortality-events record-id)
    (ok record-id)
  )
)

;; Refill feeding station
(define-public (refill-station (station-id uint) (supply-amount uint))
  (let (
    (station-data (unwrap! (map-get? feeding-stations { station-id: station-id }) err-station-not-found))
    (current-block stacks-block-height)
    (new-supply (+ (get current-supply station-data) supply-amount))
  )
    (asserts! (is-authorized-wildlife-operator tx-sender) err-unauthorized)
    (asserts! (get active station-data) err-invalid-feeding-station)
    (asserts! (<= new-supply (get capacity station-data)) err-insufficient-supplies)
    
    (map-set feeding-stations
      { station-id: station-id }
      (merge station-data {
        current-supply: new-supply,
        last-refilled: current-block,
        maintenance-needed: false
      })
    )
    
    (ok new-supply)
  )
)

;; Add authorized wildlife operator
(define-public (add-wildlife-operator
    (operator principal)
    (specialization (string-ascii 100))
    (certification-level uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set wildlife-operators
      { operator: operator }
      {
        authorized: true,
        specialization: specialization,
        certification-level: certification-level,
        added-at: u0
      }
    )
    (ok true)
  )
)

;; Remove wildlife operator authorization
(define-public (remove-wildlife-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set wildlife-operators
      { operator: operator }
      { authorized: false, specialization: "", certification-level: u0, added-at: u0 }
    )
    (ok true)
  )
)

;; Toggle winter season activity
(define-public (toggle-winter-season)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set winter-season-active (not (var-get winter-season-active)))
    (ok (var-get winter-season-active))
  )
)

;; Emergency deactivate contract
(define-public (deactivate-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-active false)
    (ok true)
  )
)

;; read only functions

;; Get animal information
(define-read-only (get-animal (animal-id uint))
  (map-get? animals { animal-id: animal-id })
)

;; Get feeding station details
(define-read-only (get-feeding-station (station-id uint))
  (map-get? feeding-stations { station-id: station-id })
)

;; Get rescue operation details
(define-read-only (get-rescue-operation (rescue-id uint))
  (map-get? rescue-operations { rescue-id: rescue-id })
)

;; Get mortality record
(define-read-only (get-mortality-record (record-id uint))
  (map-get? mortality-records { record-id: record-id })
)

;; Check if wildlife operator is authorized
(define-read-only (is-authorized-wildlife-operator (operator principal))
  (default-to false 
    (get authorized 
      (map-get? wildlife-operators { operator: operator })
    )
  )
)

;; Get contract statistics
(define-read-only (get-wildlife-stats)
  {
    total-animals: (var-get total-animals),
    total-feeding-stations: (var-get total-feeding-stations),
    total-rescue-operations: (var-get total-rescue-operations),
    mortality-events: (var-get mortality-events),
    contract-active: (var-get contract-active),
    winter-season-active: (var-get winter-season-active)
  }
)

;; Get species population data
(define-read-only (get-species-population (species (string-ascii 50)) (region-id uint))
  (map-get? species-counts { species: species, region-id: region-id })
)

;; Check station supply status
(define-read-only (get-station-supply-status (station-id uint))
  (let (
    (station-data (map-get? feeding-stations { station-id: station-id }))
  )
    (match station-data
      station (
        let (
          (current-supply (get current-supply station))
          (capacity (get capacity station))
        )
        {
          supply-level: current-supply,
          capacity: capacity,
          utilization-percent: (/ (* current-supply u100) capacity),
          needs-refill: (< current-supply critical-supply-threshold),
          low-supply: (< current-supply low-supply-threshold)
        }
      )
      none
    )
  )
)

;; Check if species is high risk
(define-read-only (is-high-risk-species (species (string-ascii 50)))
  (is-some (index-of high-risk-species species))
)

;; private functions

;; Determine species risk level
(define-private (determine-species-risk (species (string-ascii 50)))
  (if (is-some (index-of high-risk-species species))
    "high"
    (if (is-some (index-of medium-risk-species species))
      "medium"
      "low"
    )
  )
)

;; Calculate distance between two points (simplified)
(define-private (calculate-distance (x1 uint) (y1 uint) (x2 uint) (y2 uint))
  (let (
    (dx (if (> x1 x2) (- x1 x2) (- x2 x1)))
    (dy (if (> y1 y2) (- y1 y2) (- y2 y1)))
  )
    (+ dx dy) ;; Manhattan distance for simplicity
  )
)

