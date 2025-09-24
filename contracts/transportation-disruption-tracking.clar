;; transportation-disruption-tracking
;; Real-time road condition monitoring and supply chain impact assessment during blizzard conditions
;; This contract tracks transportation disruptions, route optimizations, and emergency services coordination

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-unauthorized (err u301))
(define-constant err-invalid-route (err u302))
(define-constant err-invalid-location (err u303))
(define-constant err-route-not-found (err u304))
(define-constant err-disruption-not-found (err u305))
(define-constant err-invalid-severity (err u306))
(define-constant err-invalid-coordinates (err u307))
(define-constant err-duplicate-report (err u308))
(define-constant err-outdated-report (err u309))

;; Road condition severity levels
(define-constant condition-clear u0)
(define-constant condition-light-snow u1)
(define-constant condition-moderate-snow u2)
(define-constant condition-heavy-snow u3)
(define-constant condition-ice u4)
(define-constant condition-impassable u5)

;; Priority levels for disruptions
(define-constant priority-low u1)
(define-constant priority-medium u2)
(define-constant priority-high u3)
(define-constant priority-critical u4)

;; Time constants
(define-constant report-validity-period u72) ;; ~12 hours
(define-constant route-update-interval u6)   ;; ~1 hour

;; data vars
(define-data-var total-routes uint u0)
(define-data-var total-disruptions uint u0)
(define-data-var total-emergency-calls uint u0)
(define-data-var active-disruptions uint u0)
(define-data-var system-active bool true)
(define-data-var emergency-mode bool false)

;; data maps
;; Road and route registry
(define-map routes
  { route-id: uint }
  {
    name: (string-ascii 100),
    route-type: (string-ascii 50), ;; "highway", "arterial", "local", "emergency"
    start-location-x: uint,
    start-location-y: uint,
    end-location-x: uint,
    end-location-y: uint,
    distance: uint, ;; in meters
    normal-travel-time: uint, ;; in minutes
    current-condition: uint,
    last-updated: uint,
    priority-level: uint,
    alternative-routes: (list 5 uint),
    monitored: bool
  }
)

;; Transportation disruption events
(define-map disruptions
  { disruption-id: uint }
  {
    route-id: uint,
    disruption-type: (string-ascii 50),
    severity: uint,
    location-x: uint,
    location-y: uint,
    description: (string-ascii 200),
    estimated-duration: uint, ;; in blocks
    actual-duration: (option uint),
    reported-by: principal,
    verified: bool,
    timestamp: uint,
    resolution-timestamp: (option uint),
    impact-radius: uint, ;; in meters
    affected-services: (list 10 (string-ascii 50))
  }
)

;; Supply chain impact tracking
(define-map supply-chain-impacts
  { impact-id: uint }
  {
    disruption-id: uint,
    supplier: (string-ascii 100),
    affected-goods: (list 10 (string-ascii 50)),
    estimated-delay: uint, ;; in hours
    financial-impact: uint, ;; in cents
    mitigation-actions: (string-ascii 200),
    resolved: bool,
    reported-timestamp: uint
  }
)

;; Emergency service coordination
(define-map emergency-services
  { service-id: uint }
  {
    service-type: (string-ascii 50), ;; "ambulance", "fire", "police", "tow", "maintenance"
    location-x: uint,
    location-y: uint,
    status: (string-ascii 20), ;; "available", "dispatched", "busy", "offline"
    assigned-route: (option uint),
    estimated-arrival: (option uint),
    last-update: uint,
    contact-info: (string-ascii 100),
    priority-level: uint
  }
)

;; Real-time traffic data
(define-map traffic-data
  { route-id: uint, timestamp: uint }
  {
    vehicle-count: uint,
    average-speed: uint, ;; km/h
    congestion-level: uint, ;; 0-5 scale
    incidents: uint,
    weather-impact-factor: uint, ;; 0-100 percentage
    estimated-travel-time: uint ;; in minutes
  }
)

;; Authorized traffic operators
(define-map traffic-operators
  { operator: principal }
  {
    authorized: bool,
    organization: (string-ascii 100),
    certification: (string-ascii 50),
    added-at: uint,
    access-level: uint ;; 1-5 scale
  }
)

;; Route optimization recommendations
(define-map route-recommendations
  { recommendation-id: uint }
  {
    origin-x: uint,
    origin-y: uint,
    destination-x: uint,
    destination-y: uint,
    recommended-route: uint,
    alternative-routes: (list 3 uint),
    estimated-time: uint,
    confidence-level: uint, ;; 0-100 percentage
    weather-considerations: (string-ascii 100),
    created-at: uint,
    valid-until: uint
  }
)

;; public functions

;; Register a new route
(define-public (register-route
    (name (string-ascii 100))
    (route-type (string-ascii 50))
    (start-x uint) (start-y uint)
    (end-x uint) (end-y uint)
    (distance uint)
    (normal-travel-time uint)
    (priority-level uint))
  (let (
    (route-id (+ (var-get total-routes) u1))
    (current-block stacks-block-height)
  )
    (asserts! (is-authorized-traffic-operator tx-sender) err-unauthorized)
    (asserts! (> distance u0) err-invalid-route)
    (asserts! (> normal-travel-time u0) err-invalid-route)
    (asserts! (<= priority-level priority-critical) err-invalid-severity)
    
    (map-set routes
      { route-id: route-id }
      {
        name: name,
        route-type: route-type,
        start-location-x: start-x,
        start-location-y: start-y,
        end-location-x: end-x,
        end-location-y: end-y,
        distance: distance,
        normal-travel-time: normal-travel-time,
        current-condition: condition-clear,
        last-updated: current-block,
        priority-level: priority-level,
        alternative-routes: (list),
        monitored: true
      }
    )
    
    (var-set total-routes route-id)
    (ok route-id)
  )
)

;; Report transportation disruption
(define-public (report-disruption
    (route-id uint)
    (disruption-type (string-ascii 50))
    (severity uint)
    (location-x uint) (location-y uint)
    (description (string-ascii 200))
    (estimated-duration uint)
    (impact-radius uint)
    (affected-services (list 10 (string-ascii 50))))
  (let (
    (disruption-id (+ (var-get total-disruptions) u1))
    (current-block stacks-block-height)
    (route-data (unwrap! (map-get? routes { route-id: route-id }) err-route-not-found))
  )
    (asserts! (is-authorized-traffic-operator tx-sender) err-unauthorized)
    (asserts! (<= severity condition-impassable) err-invalid-severity)
    (asserts! (> impact-radius u0) err-invalid-coordinates)
    
    (map-set disruptions
      { disruption-id: disruption-id }
      {
        route-id: route-id,
        disruption-type: disruption-type,
        severity: severity,
        location-x: location-x,
        location-y: location-y,
        description: description,
        estimated-duration: estimated-duration,
        actual-duration: none,
        reported-by: tx-sender,
        verified: false,
        timestamp: current-block,
        resolution-timestamp: none,
        impact-radius: impact-radius,
        affected-services: affected-services
      }
    )
    
    ;; Update route condition
    (map-set routes
      { route-id: route-id }
      (merge route-data {
        current-condition: severity,
        last-updated: current-block
      })
    )
    
    (var-set total-disruptions disruption-id)
    (var-set active-disruptions (+ (var-get active-disruptions) u1))
    
    ;; Activate emergency mode for critical disruptions
    (if (>= severity priority-critical)
      (var-set emergency-mode true)
      true
    )
    
    (ok disruption-id)
  )
)

;; Update traffic data
(define-public (update-traffic-data
    (route-id uint)
    (vehicle-count uint)
    (average-speed uint)
    (congestion-level uint)
    (incidents uint)
    (weather-impact-factor uint))
  (let (
    (current-block stacks-block-height)
    (route-data (unwrap! (map-get? routes { route-id: route-id }) err-route-not-found))
    (estimated-time (calculate-travel-time (get distance route-data) average-speed weather-impact-factor))
  )
    (asserts! (is-authorized-traffic-operator tx-sender) err-unauthorized)
    (asserts! (<= congestion-level u5) err-invalid-severity)
    (asserts! (<= weather-impact-factor u100) err-invalid-coordinates)
    
    (map-set traffic-data
      { route-id: route-id, timestamp: current-block }
      {
        vehicle-count: vehicle-count,
        average-speed: average-speed,
        congestion-level: congestion-level,
        incidents: incidents,
        weather-impact-factor: weather-impact-factor,
        estimated-travel-time: estimated-time
      }
    )
    
    (ok estimated-time)
  )
)

;; Resolve disruption
(define-public (resolve-disruption (disruption-id uint) (actual-duration uint))
  (let (
    (disruption-data (unwrap! (map-get? disruptions { disruption-id: disruption-id }) err-disruption-not-found))
    (current-block stacks-block-height)
    (route-id (get route-id disruption-data))
  )
    (asserts! (is-authorized-traffic-operator tx-sender) err-unauthorized)
    (asserts! (is-none (get resolution-timestamp disruption-data)) err-duplicate-report)
    
    (map-set disruptions
      { disruption-id: disruption-id }
      (merge disruption-data {
        actual-duration: (some actual-duration),
        resolution-timestamp: (some current-block)
      })
    )
    
    ;; Update route condition back to normal
    (let (
      (route-data (unwrap! (map-get? routes { route-id: route-id }) err-route-not-found))
    )
      (map-set routes
        { route-id: route-id }
        (merge route-data {
          current-condition: condition-clear,
          last-updated: current-block
        })
      )
    )
    
    (var-set active-disruptions (- (var-get active-disruptions) u1))
    
    ;; Deactivate emergency mode if no critical disruptions remain
    (if (is-eq (var-get active-disruptions) u0)
      (var-set emergency-mode false)
      true
    )
    
    (ok true)
  )
)

;; Create route recommendation
(define-public (create-route-recommendation
    (origin-x uint) (origin-y uint)
    (destination-x uint) (destination-y uint)
    (recommended-route uint)
    (alternative-routes (list 3 uint))
    (estimated-time uint)
    (confidence-level uint)
    (weather-considerations (string-ascii 100)))
  (let (
    (recommendation-id (+ (var-get total-routes) u1000)) ;; Offset to avoid conflicts
    (current-block stacks-block-height)
    (valid-until (+ current-block route-update-interval))
  )
    (asserts! (is-authorized-traffic-operator tx-sender) err-unauthorized)
    (asserts! (<= confidence-level u100) err-invalid-coordinates)
    
    (map-set route-recommendations
      { recommendation-id: recommendation-id }
      {
        origin-x: origin-x,
        origin-y: origin-y,
        destination-x: destination-x,
        destination-y: destination-y,
        recommended-route: recommended-route,
        alternative-routes: alternative-routes,
        estimated-time: estimated-time,
        confidence-level: confidence-level,
        weather-considerations: weather-considerations,
        created-at: current-block,
        valid-until: valid-until
      }
    )
    
    (ok recommendation-id)
  )
)

;; Register emergency service
(define-public (register-emergency-service
    (service-type (string-ascii 50))
    (location-x uint) (location-y uint)
    (contact-info (string-ascii 100))
    (priority-level uint))
  (let (
    (service-id (+ (var-get total-emergency-calls) u1))
    (current-block stacks-block-height)
  )
    (asserts! (is-authorized-traffic-operator tx-sender) err-unauthorized)
    (asserts! (<= priority-level priority-critical) err-invalid-severity)
    
    (map-set emergency-services
      { service-id: service-id }
      {
        service-type: service-type,
        location-x: location-x,
        location-y: location-y,
        status: "available",
        assigned-route: none,
        estimated-arrival: none,
        last-update: current-block,
        contact-info: contact-info,
        priority-level: priority-level
      }
    )
    
    (var-set total-emergency-calls service-id)
    (ok service-id)
  )
)

;; Add authorized traffic operator
(define-public (add-traffic-operator
    (operator principal)
    (organization (string-ascii 100))
    (certification (string-ascii 50))
    (access-level uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= access-level u5) err-invalid-severity)
    
    (map-set traffic-operators
      { operator: operator }
      {
        authorized: true,
        organization: organization,
        certification: certification,
        added-at: u0,
        access-level: access-level
      }
    )
    (ok true)
  )
)

;; Remove traffic operator
(define-public (remove-traffic-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set traffic-operators
      { operator: operator }
      { authorized: false, organization: "", certification: "", added-at: u0, access-level: u0 }
    )
    (ok true)
  )
)

;; Toggle emergency mode manually
(define-public (toggle-emergency-mode)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set emergency-mode (not (var-get emergency-mode)))
    (ok (var-get emergency-mode))
  )
)

;; read only functions

;; Get route information
(define-read-only (get-route (route-id uint))
  (map-get? routes { route-id: route-id })
)

;; Get disruption details
(define-read-only (get-disruption (disruption-id uint))
  (map-get? disruptions { disruption-id: disruption-id })
)

;; Get traffic data
(define-read-only (get-traffic-data (route-id uint) (timestamp uint))
  (map-get? traffic-data { route-id: route-id, timestamp: timestamp })
)

;; Get emergency service info
(define-read-only (get-emergency-service (service-id uint))
  (map-get? emergency-services { service-id: service-id })
)

;; Get route recommendation
(define-read-only (get-route-recommendation (recommendation-id uint))
  (map-get? route-recommendations { recommendation-id: recommendation-id })
)

;; Check if traffic operator is authorized
(define-read-only (is-authorized-traffic-operator (operator principal))
  (default-to false 
    (get authorized 
      (map-get? traffic-operators { operator: operator })
    )
  )
)

;; Get system statistics
(define-read-only (get-transportation-stats)
  {
    total-routes: (var-get total-routes),
    total-disruptions: (var-get total-disruptions),
    active-disruptions: (var-get active-disruptions),
    total-emergency-calls: (var-get total-emergency-calls),
    system-active: (var-get system-active),
    emergency-mode: (var-get emergency-mode)
  }
)

;; Get route condition status
(define-read-only (get-route-condition (route-id uint))
  (let (
    (route-data (map-get? routes { route-id: route-id }))
  )
    (match route-data
      route {
        condition: (get current-condition route),
        condition-text: (condition-to-text (get current-condition route)),
        last-updated: (get last-updated route),
        priority: (get priority-level route)
      }
      none
    )
  )
)

;; Check if route is passable
(define-read-only (is-route-passable (route-id uint))
  (let (
    (route-data (map-get? routes { route-id: route-id }))
  )
    (match route-data
      route (< (get current-condition route) condition-impassable)
      false
    )
  )
)

;; Get active disruptions count by severity
(define-read-only (get-disruptions-by-severity (severity uint))
  ;; This would require iteration in a full implementation
  ;; For now, returning a placeholder
  (if (<= severity condition-impassable) u1 u0)
)

;; private functions

;; Calculate estimated travel time based on distance, speed, and weather impact
(define-private (calculate-travel-time (distance uint) (speed uint) (weather-factor uint))
  (let (
    (base-time (/ (* distance u60) (* speed u1000))) ;; Convert to minutes
    (weather-multiplier (+ u100 weather-factor)) ;; Add weather delay percentage
  )
    (/ (* base-time weather-multiplier) u100)
  )
)

;; Convert condition code to readable text
(define-private (condition-to-text (condition uint))
  (if (is-eq condition condition-clear)
    "clear"
    (if (is-eq condition condition-light-snow)
      "light-snow"
      (if (is-eq condition condition-moderate-snow)
        "moderate-snow"
        (if (is-eq condition condition-heavy-snow)
          "heavy-snow"
          (if (is-eq condition condition-ice)
            "icy"
            "impassable"
          )
        )
      )
    )
  )
)

;; Determine if conditions warrant emergency response
(define-private (requires-emergency-response (severity uint) (affected-services-count uint))
  (or (>= severity priority-critical) (> affected-services-count u5))
)

