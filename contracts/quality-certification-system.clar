;; Quality Certification System Contract
;; Automated quality verification using IoT sensor data and third-party certifications

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_PRODUCT_NOT_FOUND (err u201))
(define-constant ERR_INVALID_INPUT (err u202))
(define-constant ERR_ALREADY_EXISTS (err u203))
(define-constant ERR_CERTIFICATION_NOT_FOUND (err u204))
(define-constant ERR_INVALID_SENSOR_DATA (err u205))
(define-constant ERR_QUALITY_THRESHOLD_FAILED (err u206))
(define-constant ERR_EXPIRED_CERTIFICATION (err u207))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Quality thresholds
(define-constant MIN_TEMPERATURE u0)      ;; 0C in decicelsius (0)
(define-constant MAX_TEMPERATURE u500)    ;; 50C in decicelsius (500)
(define-constant MIN_HUMIDITY u100)       ;; 10% in basis points (100)
(define-constant MAX_HUMIDITY u900)       ;; 90% in basis points (900)
(define-constant MIN_QUALITY_SCORE u600)  ;; Minimum quality score (60%)

;; Quality data structure for products
(define-map product-quality-data
    { product-id: (string-ascii 64) }
    {
        current-temperature: uint,
        current-humidity: uint,
        quality-score: uint,
        last-updated: uint,
        total-readings: uint,
        passed-checks: uint,
        failed-checks: uint,
        is-compliant: bool
    }
)

;; IoT sensor readings history
(define-map sensor-readings
    { product-id: (string-ascii 64), reading-id: uint }
    {
        temperature: uint,
        humidity: uint,
        pressure: (optional uint),
        timestamp: uint,
        sensor-id: (string-ascii 64),
        location: (string-ascii 128),
        reading-quality: uint
    }
)

;; Reading counter for each product
(define-map product-reading-counter
    { product-id: (string-ascii 64) }
    { reading-count: uint }
)

;; Third-party certifications
(define-map certifications
    { product-id: (string-ascii 64), cert-id: uint }
    {
        cert-name: (string-ascii 128),
        issuing-authority: (string-ascii 128),
        cert-type: (string-ascii 64),
        issued-date: uint,
        expiry-date: uint,
        cert-status: (string-ascii 32),
        verification-url: (optional (string-ascii 256))
    }
)

;; Certification counter for each product
(define-map product-cert-counter
    { product-id: (string-ascii 64) }
    { cert-count: uint }
)

;; Quality alerts and violations
(define-map quality-alerts
    { product-id: (string-ascii 64), alert-id: uint }
    {
        alert-type: (string-ascii 64),
        severity: (string-ascii 32),
        description: (string-ascii 256),
        timestamp: uint,
        resolved: bool,
        resolution-notes: (optional (string-ascii 256))
    }
)

;; Alert counter for each product
(define-map product-alert-counter
    { product-id: (string-ascii 64) }
    { alert-count: uint }
)

;; Compliance reports
(define-map compliance-reports
    { product-id: (string-ascii 64), report-id: uint }
    {
        report-date: uint,
        compliance-score: uint,
        total-tests: uint,
        passed-tests: uint,
        failed-tests: uint,
        inspector: principal,
        report-notes: (string-ascii 512)
    }
)

;; Report counter for each product
(define-map product-report-counter
    { product-id: (string-ascii 64) }
    { report-count: uint }
)

;; Initialize quality tracking for a product
(define-public (initialize-quality-tracking (product-id (string-ascii 64)))
    (let ((current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
        (asserts! (> (len product-id) u0) ERR_INVALID_INPUT)
        (asserts! (is-none (map-get? product-quality-data { product-id: product-id })) ERR_ALREADY_EXISTS)
        
        ;; Initialize quality data
        (map-set product-quality-data
            { product-id: product-id }
            {
                current-temperature: u250,  ;; Default 25C
                current-humidity: u500,      ;; Default 50%
                quality-score: u1000,        ;; Start with 100%
                last-updated: current-timestamp,
                total-readings: u0,
                passed-checks: u0,
                failed-checks: u0,
                is-compliant: true
            }
        )
        
        ;; Initialize counters
        (map-set product-reading-counter { product-id: product-id } { reading-count: u0 })
        (map-set product-cert-counter { product-id: product-id } { cert-count: u0 })
        (map-set product-alert-counter { product-id: product-id } { alert-count: u0 })
        (map-set product-report-counter { product-id: product-id } { report-count: u0 })
        
        (ok product-id)
    )
)

;; Record IoT sensor data
(define-public (record-sensor-data
    (product-id (string-ascii 64))
    (temperature uint)           ;; Temperature in decicelsius (25C = 250)
    (humidity uint)             ;; Humidity in basis points (50% = 500)
    (sensor-id (string-ascii 64))
    (location (string-ascii 128))
    (pressure (optional uint))
)
    (let (
        (quality-data (unwrap! (map-get? product-quality-data { product-id: product-id }) ERR_PRODUCT_NOT_FOUND))
        (current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (reading-data (default-to { reading-count: u0 } (map-get? product-reading-counter { product-id: product-id })))
        (new-reading-id (+ (get reading-count reading-data) u1))
        (temp-ok (and (>= temperature MIN_TEMPERATURE) (<= temperature MAX_TEMPERATURE)))
        (humidity-ok (and (>= humidity MIN_HUMIDITY) (<= humidity MAX_HUMIDITY)))
        (reading-quality (if (and temp-ok humidity-ok) u100 u0))  ;; 100% if within range, 0% if not
    )
        (asserts! (> (len sensor-id) u0) ERR_INVALID_INPUT)
        (asserts! (> temperature u0) ERR_INVALID_SENSOR_DATA)
        (asserts! (> humidity u0) ERR_INVALID_SENSOR_DATA)
        
        ;; Record sensor reading
        (map-set sensor-readings
            { product-id: product-id, reading-id: new-reading-id }
            {
                temperature: temperature,
                humidity: humidity,
                pressure: pressure,
                timestamp: current-timestamp,
                sensor-id: sensor-id,
                location: location,
                reading-quality: reading-quality
            }
        )
        
        ;; Update reading counter
        (map-set product-reading-counter
            { product-id: product-id }
            { reading-count: new-reading-id }
        )
        
        ;; Calculate new quality score
        (let (
            (total-readings (+ (get total-readings quality-data) u1))
            (passed-checks (+ (get passed-checks quality-data) (if (and temp-ok humidity-ok) u1 u0)))
            (failed-checks (+ (get failed-checks quality-data) (if (and temp-ok humidity-ok) u0 u1)))
            (new-quality-score (/ (* passed-checks u1000) total-readings))
            (is-compliant (>= new-quality-score MIN_QUALITY_SCORE))
        )
            ;; Update quality data
            (map-set product-quality-data
                { product-id: product-id }
                {
                    current-temperature: temperature,
                    current-humidity: humidity,
                    quality-score: new-quality-score,
                    last-updated: current-timestamp,
                    total-readings: total-readings,
                    passed-checks: passed-checks,
                    failed-checks: failed-checks,
                    is-compliant: is-compliant
                }
            )
            
            ;; Create alert if quality threshold failed
            (if (not is-compliant)
                (begin 
                    (unwrap-panic (create-quality-alert product-id "quality-threshold" "high" "Product quality score below minimum threshold"))
                    true
                )
                true
            )
            
            ;; Create alert for temperature violation
            (if (not temp-ok)
                (begin 
                    (unwrap-panic (create-quality-alert product-id "temperature-violation" "medium" "Temperature reading outside acceptable range"))
                    true
                )
                true
            )
            
            ;; Create alert for humidity violation
            (if (not humidity-ok)
                (begin 
                    (unwrap-panic (create-quality-alert product-id "humidity-violation" "medium" "Humidity reading outside acceptable range"))
                    true
                )
                true
            )
            
            (ok new-reading-id)
        )
    )
)

;; Add third-party certification
(define-public (add-certification
    (product-id (string-ascii 64))
    (cert-name (string-ascii 128))
    (issuing-authority (string-ascii 128))
    (cert-type (string-ascii 64))
    (expiry-date uint)
    (verification-url (optional (string-ascii 256)))
)
    (let (
        (current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (cert-data (default-to { cert-count: u0 } (map-get? product-cert-counter { product-id: product-id })))
        (new-cert-id (+ (get cert-count cert-data) u1))
    )
        (asserts! (is-some (map-get? product-quality-data { product-id: product-id })) ERR_PRODUCT_NOT_FOUND)
        (asserts! (> (len cert-name) u0) ERR_INVALID_INPUT)
        (asserts! (> (len issuing-authority) u0) ERR_INVALID_INPUT)
        (asserts! (> expiry-date current-timestamp) ERR_INVALID_INPUT)
        
        ;; Add certification
        (map-set certifications
            { product-id: product-id, cert-id: new-cert-id }
            {
                cert-name: cert-name,
                issuing-authority: issuing-authority,
                cert-type: cert-type,
                issued-date: current-timestamp,
                expiry-date: expiry-date,
                cert-status: "active",
                verification-url: verification-url
            }
        )
        
        ;; Update certification counter
        (map-set product-cert-counter
            { product-id: product-id }
            { cert-count: new-cert-id }
        )
        
        (ok new-cert-id)
    )
)

;; Create quality alert
(define-private (create-quality-alert
    (product-id (string-ascii 64))
    (alert-type (string-ascii 64))
    (severity (string-ascii 32))
    (description (string-ascii 256))
)
    (let (
        (current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (alert-data (default-to { alert-count: u0 } (map-get? product-alert-counter { product-id: product-id })))
        (new-alert-id (+ (get alert-count alert-data) u1))
    )
        ;; Create alert
        (map-set quality-alerts
            { product-id: product-id, alert-id: new-alert-id }
            {
                alert-type: alert-type,
                severity: severity,
                description: description,
                timestamp: current-timestamp,
                resolved: false,
                resolution-notes: none
            }
        )
        
        ;; Update alert counter
        (map-set product-alert-counter
            { product-id: product-id }
            { alert-count: new-alert-id }
        )
        
        (ok new-alert-id)
    )
)

;; Resolve quality alert
(define-public (resolve-alert
    (product-id (string-ascii 64))
    (alert-id uint)
    (resolution-notes (string-ascii 256))
)
    (let ((alert-data (unwrap! (map-get? quality-alerts { product-id: product-id, alert-id: alert-id }) ERR_PRODUCT_NOT_FOUND)))
        (asserts! (not (get resolved alert-data)) ERR_INVALID_INPUT)
        
        ;; Update alert with resolution
        (map-set quality-alerts
            { product-id: product-id, alert-id: alert-id }
            (merge alert-data {
                resolved: true,
                resolution-notes: (some resolution-notes)
            })
        )
        
        (ok alert-id)
    )
)

;; Generate compliance report
(define-public (generate-compliance-report
    (product-id (string-ascii 64))
    (total-tests uint)
    (passed-tests uint)
    (report-notes (string-ascii 512))
)
    (let (
        (quality-data (unwrap! (map-get? product-quality-data { product-id: product-id }) ERR_PRODUCT_NOT_FOUND))
        (current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (report-data (default-to { report-count: u0 } (map-get? product-report-counter { product-id: product-id })))
        (new-report-id (+ (get report-count report-data) u1))
        (failed-tests (- total-tests passed-tests))
        (compliance-score (if (> total-tests u0) (/ (* passed-tests u1000) total-tests) u0))
    )
        (asserts! (>= total-tests passed-tests) ERR_INVALID_INPUT)
        (asserts! (> total-tests u0) ERR_INVALID_INPUT)
        
        ;; Create compliance report
        (map-set compliance-reports
            { product-id: product-id, report-id: new-report-id }
            {
                report-date: current-timestamp,
                compliance-score: compliance-score,
                total-tests: total-tests,
                passed-tests: passed-tests,
                failed-tests: failed-tests,
                inspector: tx-sender,
                report-notes: report-notes
            }
        )
        
        ;; Update report counter
        (map-set product-report-counter
            { product-id: product-id }
            { report-count: new-report-id }
        )
        
        (ok new-report-id)
    )
)

;; Read-only functions

;; Get product quality data
(define-read-only (get-quality-data (product-id (string-ascii 64)))
    (map-get? product-quality-data { product-id: product-id })
)

;; Get sensor reading
(define-read-only (get-sensor-reading (product-id (string-ascii 64)) (reading-id uint))
    (map-get? sensor-readings { product-id: product-id, reading-id: reading-id })
)

;; Get reading count
(define-read-only (get-reading-count (product-id (string-ascii 64)))
    (default-to { reading-count: u0 } (map-get? product-reading-counter { product-id: product-id }))
)

;; Get certification
(define-read-only (get-certification (product-id (string-ascii 64)) (cert-id uint))
    (map-get? certifications { product-id: product-id, cert-id: cert-id })
)

;; Get certification count
(define-read-only (get-certification-count (product-id (string-ascii 64)))
    (default-to { cert-count: u0 } (map-get? product-cert-counter { product-id: product-id }))
)

;; Get quality alert
(define-read-only (get-quality-alert (product-id (string-ascii 64)) (alert-id uint))
    (map-get? quality-alerts { product-id: product-id, alert-id: alert-id })
)

;; Get alert count
(define-read-only (get-alert-count (product-id (string-ascii 64)))
    (default-to { alert-count: u0 } (map-get? product-alert-counter { product-id: product-id }))
)

;; Get compliance report
(define-read-only (get-compliance-report (product-id (string-ascii 64)) (report-id uint))
    (map-get? compliance-reports { product-id: product-id, report-id: report-id })
)

;; Get report count
(define-read-only (get-report-count (product-id (string-ascii 64)))
    (default-to { report-count: u0 } (map-get? product-report-counter { product-id: product-id }))
)

;; Check if product is compliant
(define-read-only (is-product-compliant (product-id (string-ascii 64)))
    (match (map-get? product-quality-data { product-id: product-id })
        quality-data (ok (get is-compliant quality-data))
        ERR_PRODUCT_NOT_FOUND
    )
)
