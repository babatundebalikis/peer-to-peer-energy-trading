;; Energy Production Tracker Contract
;; Monitors energy production from renewable sources and manages certificates

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_INVALID_SOURCE (err u402))
(define-constant ERR_CERTIFICATE_EXISTS (err u403))
(define-constant ERR_INSUFFICIENT_SURPLUS (err u405))

;; Data Variables
(define-data-var next-producer-id uint u1)
(define-data-var next-certificate-id uint u1)
(define-data-var total-renewable-production uint u0)
(define-data-var total-grid-consumption uint u0)

;; Data Maps
(define-map energy-producers
    { producer-id: uint }
    {
        owner: principal,
        location: (string-ascii 64),
        source-type: (string-ascii 32),
        capacity: uint,
        total-produced: uint,
        current-surplus: uint,
        is-active: bool,
        certification-level: (string-ascii 16)
    }
)

(define-map production-records
    { producer-id: uint, timestamp: uint }
    {
        amount-produced: uint,
        amount-consumed: uint,
        surplus-generated: uint,
        efficiency-rating: uint,
        weather-conditions: (string-ascii 32)
    }
)

(define-map green-certificates
    { certificate-id: uint }
    {
        producer-id: uint,
        energy-amount: uint,
        issue-date: uint,
        expiry-date: uint,
        verification-status: (string-ascii 16),
        carbon-offset: uint
    }
)

(define-map consumption-patterns
    { consumer: principal, date: uint }
    {
        total-consumption: uint,
        peak-hour-usage: uint,
        renewable-percentage: uint,
        cost-saved: uint
    }
)

(define-map grid-integration-metrics
    { grid-section: uint, timestamp: uint }
    {
        total-injection: uint,
        stability-score: uint,
        load-balance-factor: uint,
        frequency-regulation: uint
    }
)

;; Public Functions

;; Register a new energy producer
(define-public (register-producer 
    (location (string-ascii 64))
    (source-type (string-ascii 32))
    (capacity uint)
    (certification-level (string-ascii 16))
    )
    (let (
        (producer-id (var-get next-producer-id))
    )
        (asserts! (> capacity u0) ERR_INVALID_AMOUNT)
        (asserts! (or (is-eq source-type "solar") 
                     (is-eq source-type "wind")
                     (is-eq source-type "hydro")
                     (is-eq source-type "biomass")) ERR_INVALID_SOURCE)
        
        (map-set energy-producers
            { producer-id: producer-id }
            {
                owner: tx-sender,
                location: location,
                source-type: source-type,
                capacity: capacity,
                total-produced: u0,
                current-surplus: u0,
                is-active: true,
                certification-level: certification-level
            }
        )
        
        (var-set next-producer-id (+ producer-id u1))
        (ok producer-id)
    )
)

;; Record energy production data
(define-public (record-production
    (producer-id uint)
    (amount-produced uint)
    (amount-consumed uint)
    (efficiency-rating uint)
    (weather-conditions (string-ascii 32))
    )
    (let (
        (producer-data (unwrap! (map-get? energy-producers { producer-id: producer-id }) ERR_NOT_FOUND))
        (surplus (if (> amount-produced amount-consumed) (- amount-produced amount-consumed) u0))
        (timestamp burn-block-height)
    )
        (asserts! (is-eq (get owner producer-data) tx-sender) ERR_UNAUTHORIZED)
        (asserts! (get is-active producer-data) ERR_UNAUTHORIZED)
        (asserts! (<= amount-produced (get capacity producer-data)) ERR_INVALID_AMOUNT)
        
        ;; Update production record
        (map-set production-records
            { producer-id: producer-id, timestamp: timestamp }
            {
                amount-produced: amount-produced,
                amount-consumed: amount-consumed,
                surplus-generated: surplus,
                efficiency-rating: efficiency-rating,
                weather-conditions: weather-conditions
            }
        )
        
        ;; Update producer totals
        (map-set energy-producers
            { producer-id: producer-id }
            (merge producer-data {
                total-produced: (+ (get total-produced producer-data) amount-produced),
                current-surplus: surplus
            })
        )
        
        ;; Update global statistics
        (var-set total-renewable-production 
            (+ (var-get total-renewable-production) amount-produced))
        (var-set total-grid-consumption 
            (+ (var-get total-grid-consumption) amount-consumed))
        
        (ok surplus)
    )
)

;; Issue green energy certificate
(define-public (issue-green-certificate
    (producer-id uint)
    (energy-amount uint)
    (expiry-days uint)
    (carbon-offset uint)
    )
    (let (
        (certificate-id (var-get next-certificate-id))
        (producer-data (unwrap! (map-get? energy-producers { producer-id: producer-id }) ERR_NOT_FOUND))
        (current-time burn-block-height)
    )
        (asserts! (is-eq (get owner producer-data) tx-sender) ERR_UNAUTHORIZED)
        (asserts! (>= (get current-surplus producer-data) energy-amount) ERR_INSUFFICIENT_SURPLUS)
        (asserts! (> energy-amount u0) ERR_INVALID_AMOUNT)
        
        (map-set green-certificates
            { certificate-id: certificate-id }
            {
                producer-id: producer-id,
                energy-amount: energy-amount,
                issue-date: current-time,
                expiry-date: (+ current-time (* expiry-days u144)), ;; Assuming 144 blocks per day
                verification-status: "verified",
                carbon-offset: carbon-offset
            }
        )
        
        ;; Reduce producer surplus
        (map-set energy-producers
            { producer-id: producer-id }
            (merge producer-data {
                current-surplus: (- (get current-surplus producer-data) energy-amount)
            })
        )
        
        (var-set next-certificate-id (+ certificate-id u1))
        (ok certificate-id)
    )
)

;; Track consumption patterns
(define-public (track-consumption
    (consumer principal)
    (total-consumption uint)
    (peak-hour-usage uint)
    (renewable-percentage uint)
    (cost-saved uint)
    )
    (let (
        (date burn-block-height)
    )
        (asserts! (<= renewable-percentage u100) ERR_INVALID_AMOUNT)
        (asserts! (<= peak-hour-usage total-consumption) ERR_INVALID_AMOUNT)
        
        (map-set consumption-patterns
            { consumer: consumer, date: date }
            {
                total-consumption: total-consumption,
                peak-hour-usage: peak-hour-usage,
                renewable-percentage: renewable-percentage,
                cost-saved: cost-saved
            }
        )
        
        (ok true)
    )
)

;; Update grid integration metrics
(define-public (update-grid-metrics
    (grid-section uint)
    (total-injection uint)
    (stability-score uint)
    (load-balance-factor uint)
    (frequency-regulation uint)
    )
    (let (
        (timestamp burn-block-height)
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (<= stability-score u100) ERR_INVALID_AMOUNT)
        
        (map-set grid-integration-metrics
            { grid-section: grid-section, timestamp: timestamp }
            {
                total-injection: total-injection,
                stability-score: stability-score,
                load-balance-factor: load-balance-factor,
                frequency-regulation: frequency-regulation
            }
        )
        
        (ok true)
    )
)

;; Deactivate producer
(define-public (deactivate-producer (producer-id uint))
    (let (
        (producer-data (unwrap! (map-get? energy-producers { producer-id: producer-id }) ERR_NOT_FOUND))
    )
        (asserts! (is-eq (get owner producer-data) tx-sender) ERR_UNAUTHORIZED)
        
        (map-set energy-producers
            { producer-id: producer-id }
            (merge producer-data { is-active: false })
        )
        
        (ok true)
    )
)

;; Read-only Functions

;; Get producer information
(define-read-only (get-producer-info (producer-id uint))
    (map-get? energy-producers { producer-id: producer-id })
)

;; Get production record
(define-read-only (get-production-record (producer-id uint) (timestamp uint))
    (map-get? production-records { producer-id: producer-id, timestamp: timestamp })
)

;; Get certificate details
(define-read-only (get-certificate (certificate-id uint))
    (map-get? green-certificates { certificate-id: certificate-id })
)

;; Get consumption pattern
(define-read-only (get-consumption-pattern (consumer principal) (date uint))
    (map-get? consumption-patterns { consumer: consumer, date: date })
)

;; Get grid metrics
(define-read-only (get-grid-metrics (grid-section uint) (timestamp uint))
    (map-get? grid-integration-metrics { grid-section: grid-section, timestamp: timestamp })
)

;; Get total renewable production
(define-read-only (get-total-renewable-production)
    (var-get total-renewable-production)
)

;; Get total grid consumption
(define-read-only (get-total-grid-consumption)
    (var-get total-grid-consumption)
)

;; Calculate grid efficiency
(define-read-only (calculate-grid-efficiency)
    (let (
        (production (var-get total-renewable-production))
        (consumption (var-get total-grid-consumption))
    )
        (if (> consumption u0)
            (/ (* production u100) consumption)
            u0
        )
    )
)

