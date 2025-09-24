;; snow-load-monitoring
;; Structural sensors measuring snow weight on buildings and tree canopy stress analysis
;; This contract monitors snow accumulation on structures and issues alerts when load limits are approached

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-invalid-sensor (err u102))
(define-constant err-invalid-measurement (err u103))
(define-constant err-threshold-exceeded (err u104))
(define-constant err-sensor-not-found (err u105))
(define-constant err-invalid-structure (err u106))
(define-constant err-measurement-too-old (err u107))

;; Maximum snow load threshold (in kg/m2)
(define-constant max-snow-load u250)
(define-constant critical-snow-load u200)
(define-constant warning-snow-load u150)

;; Time constants (in block height)
(define-constant measurement-validity-period u144) ;; ~24 hours

;; data vars
(define-data-var total-sensors uint u0)
(define-data-var total-structures uint u0)
(define-data-var total-measurements uint u0)
(define-data-var emergency-alerts-count uint u0)
(define-data-var contract-paused bool false)

;; data maps
;; Sensor registry with metadata
(define-map sensors
  { sensor-id: uint }
  {
    owner: principal,
    structure-id: uint,
    location: (string-ascii 100),
    sensor-type: (string-ascii 50),
    max-capacity: uint,
    calibration-date: uint,
    active: bool,
    last-maintenance: uint
  }
)

;; Structure information
(define-map structures
  { structure-id: uint }
  {
    name: (string-ascii 100),
    structure-type: (string-ascii 50),
    max-load-capacity: uint,
    safety-margin: uint,
    construction-material: (string-ascii 50),
    year-built: uint,
    last-inspection: uint,
    risk-level: (string-ascii 20)
  }
)

;; Snow load measurements
(define-map measurements
  { measurement-id: uint }
  {
    sensor-id: uint,
    structure-id: uint,
    snow-weight: uint, ;; kg/m2
    temperature: int, ;; Celsius * 10 (for precision)
    humidity: uint, ;; percentage
    wind-speed: uint, ;; km/h
    timestamp: uint,
    verified: bool,
    alert-level: (string-ascii 20)
  }
)

;; Alert history
(define-map alerts
  { alert-id: uint }
  {
    structure-id: uint,
    alert-type: (string-ascii 50),
    severity: (string-ascii 20),
    message: (string-ascii 200),
    timestamp: uint,
    resolved: bool,
    resolution-timestamp: (option uint)
  }
)

;; Authorized sensor operators
(define-map authorized-operators
  { operator: principal }
  { authorized: bool, added-at: uint }
)

;; Structure load history for analysis
(define-map daily-load-summary
  { structure-id: uint, date: uint }
  {
    max-load: uint,
    avg-load: uint,
    min-load: uint,
    measurement-count: uint
  }
)

;; public functions

;; Register a new sensor
(define-public (register-sensor 
    (structure-id uint) 
    (location (string-ascii 100)) 
    (sensor-type (string-ascii 50))
    (max-capacity uint))
  (let (
    (sensor-id (+ (var-get total-sensors) u1))
    (current-block stacks-block-height)
  )
    (asserts! (> max-capacity u0) err-invalid-sensor)
    (asserts! (is-authorized-operator tx-sender) err-unauthorized)
    
    (map-set sensors
      { sensor-id: sensor-id }
      {
        owner: tx-sender,
        structure-id: structure-id,
        location: location,
        sensor-type: sensor-type,
        max-capacity: max-capacity,
        calibration-date: current-block,
        active: true,
        last-maintenance: current-block
      }
    )
    
    (var-set total-sensors sensor-id)
    (ok sensor-id)
  )
)

;; Register a new structure
(define-public (register-structure
    (name (string-ascii 100))
    (structure-type (string-ascii 50))
    (max-load-capacity uint)
    (safety-margin uint)
    (construction-material (string-ascii 50))
    (year-built uint))
  (let (
    (structure-id (+ (var-get total-structures) u1))
    (current-block stacks-block-height)
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> max-load-capacity u0) err-invalid-structure)
    (asserts! (>= year-built u1900) err-invalid-structure)
    
    (map-set structures
      { structure-id: structure-id }
      {
        name: name,
        structure-type: structure-type,
        max-load-capacity: max-load-capacity,
        safety-margin: safety-margin,
        construction-material: construction-material,
        year-built: year-built,
        last-inspection: current-block,
        risk-level: "low"
      }
    )
    
    (var-set total-structures structure-id)
    (ok structure-id)
  )
)

;; Submit a snow load measurement
(define-public (submit-measurement
    (sensor-id uint)
    (snow-weight uint)
    (temperature int)
    (humidity uint)
    (wind-speed uint))
  (let (
    (measurement-id (+ (var-get total-measurements) u1))
    (current-block stacks-block-height)
    (sensor-data (unwrap! (map-get? sensors { sensor-id: sensor-id }) err-sensor-not-found))
    (structure-id (get structure-id sensor-data))
    (alert-level (determine-alert-level snow-weight))
  )
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (get active sensor-data) err-invalid-sensor)
    (asserts! (<= snow-weight (get max-capacity sensor-data)) err-invalid-measurement)
    (asserts! (<= humidity u100) err-invalid-measurement)
    
    (map-set measurements
      { measurement-id: measurement-id }
      {
        sensor-id: sensor-id,
        structure-id: structure-id,
        snow-weight: snow-weight,
        temperature: temperature,
        humidity: humidity,
        wind-speed: wind-speed,
        timestamp: current-block,
        verified: false,
        alert-level: alert-level
      }
    )
    
    (var-set total-measurements measurement-id)
    
    ;; Trigger alert if threshold exceeded
    (if (>= snow-weight critical-snow-load)
      (try! (create-alert structure-id "critical-load" "critical" 
        "Critical snow load detected - immediate action required"))
      (if (>= snow-weight warning-snow-load)
        (try! (create-alert structure-id "warning-load" "warning" 
          "Warning snow load level reached - monitor closely"))
        true
      )
    )
    
    (ok measurement-id)
  )
)

;; Verify a measurement (by authorized operators)
(define-public (verify-measurement (measurement-id uint))
  (let (
    (measurement-data (unwrap! (map-get? measurements { measurement-id: measurement-id }) err-invalid-measurement))
  )
    (asserts! (is-authorized-operator tx-sender) err-unauthorized)
    (asserts! (not (get verified measurement-data)) err-invalid-measurement)
    
    (map-set measurements
      { measurement-id: measurement-id }
      (merge measurement-data { verified: true })
    )
    
    (ok true)
  )
)

;; Create an alert
(define-public (create-alert 
    (structure-id uint)
    (alert-type (string-ascii 50))
    (severity (string-ascii 20))
    (message (string-ascii 200)))
  (let (
    (alert-id (+ (var-get emergency-alerts-count) u1))
    (current-block stacks-block-height)
  )
    (asserts! (is-some (map-get? structures { structure-id: structure-id })) err-invalid-structure)
    
    (map-set alerts
      { alert-id: alert-id }
      {
        structure-id: structure-id,
        alert-type: alert-type,
        severity: severity,
        message: message,
        timestamp: current-block,
        resolved: false,
        resolution-timestamp: none
      }
    )
    
    (var-set emergency-alerts-count alert-id)
    (ok alert-id)
  )
)

;; Resolve an alert
(define-public (resolve-alert (alert-id uint))
  (let (
    (alert-data (unwrap! (map-get? alerts { alert-id: alert-id }) err-invalid-measurement))
    (current-block stacks-block-height)
  )
    (asserts! (is-authorized-operator tx-sender) err-unauthorized)
    (asserts! (not (get resolved alert-data)) err-invalid-measurement)
    
    (map-set alerts
      { alert-id: alert-id }
      (merge alert-data { 
        resolved: true, 
        resolution-timestamp: (some current-block) 
      })
    )
    
    (ok true)
  )
)

;; Add authorized operator (owner only)
(define-public (add-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-operators
      { operator: operator }
      { authorized: true, added-at: u0 }
    )
    (ok true)
  )
)

;; Remove operator authorization (owner only)
(define-public (remove-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-operators
      { operator: operator }
      { authorized: false, added-at: u0 }
    )
    (ok true)
  )
)

;; Emergency pause contract (owner only)
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

;; Resume contract operations (owner only)
(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; read only functions

;; Get sensor information
(define-read-only (get-sensor (sensor-id uint))
  (map-get? sensors { sensor-id: sensor-id })
)

;; Get structure information
(define-read-only (get-structure (structure-id uint))
  (map-get? structures { structure-id: structure-id })
)

;; Get measurement data
(define-read-only (get-measurement (measurement-id uint))
  (map-get? measurements { measurement-id: measurement-id })
)

;; Get alert information
(define-read-only (get-alert (alert-id uint))
  (map-get? alerts { alert-id: alert-id })
)

;; Check if operator is authorized
(define-read-only (is-authorized-operator (operator principal))
  (default-to false 
    (get authorized 
      (map-get? authorized-operators { operator: operator })
    )
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-sensors: (var-get total-sensors),
    total-structures: (var-get total-structures),
    total-measurements: (var-get total-measurements),
    emergency-alerts-count: (var-get emergency-alerts-count),
    contract-paused: (var-get contract-paused)
  }
)

;; Get current snow load for a structure (latest measurement)
(define-read-only (get-current-load (structure-id uint))
  (let (
    (latest-measurement-id (var-get total-measurements))
  )
    ;; This is a simplified version - in practice, you'd iterate to find the latest for this structure
    (map-get? measurements { measurement-id: latest-measurement-id })
  )
)

;; Check if structure is at risk
(define-read-only (is-structure-at-risk (structure-id uint))
  (let (
    (structure-data (map-get? structures { structure-id: structure-id }))
  )
    (match structure-data
      structure-info (not (is-eq (get risk-level structure-info) "low"))
      false
    )
  )
)

;; private functions

;; Determine alert level based on snow weight
(define-private (determine-alert-level (snow-weight uint))
  (if (>= snow-weight critical-snow-load)
    "critical"
    (if (>= snow-weight warning-snow-load)
      "warning"
      "normal"
    )
  )
)

