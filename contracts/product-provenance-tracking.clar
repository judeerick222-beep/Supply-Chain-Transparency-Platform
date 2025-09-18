;; Product Provenance Tracking Contract
;; Immutable product journey tracking from origin to consumer

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PRODUCT_NOT_FOUND (err u101))
(define-constant ERR_BATCH_NOT_FOUND (err u102))
(define-constant ERR_INVALID_INPUT (err u103))
(define-constant ERR_ALREADY_EXISTS (err u104))
(define-constant ERR_INVALID_STAGE (err u105))
(define-constant ERR_INVALID_TIMESTAMP (err u106))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Product structure
(define-map products
    { product-id: (string-ascii 64) }
    {
        batch-id: (string-ascii 64),
        product-name: (string-ascii 128),
        origin-location: (string-ascii 128),
        manufacturer: principal,
        created-timestamp: uint,
        current-owner: principal,
        current-location: (string-ascii 128),
        current-stage: (string-ascii 64),
        is-active: bool
    }
)

;; Batch information
(define-map batches
    { batch-id: (string-ascii 64) }
    {
        batch-name: (string-ascii 128),
        total-products: uint,
        created-by: principal,
        created-timestamp: uint,
        origin-location: (string-ascii 128),
        is-active: bool
    }
)

;; Journey tracking for each product
(define-map product-journey
    { product-id: (string-ascii 64), stage-id: uint }
    {
        stage-name: (string-ascii 64),
        location: (string-ascii 128),
        handler: principal,
        timestamp: uint,
        notes: (string-ascii 256)
    }
)

;; Product stage counter for journey tracking
(define-map product-stage-counter
    { product-id: (string-ascii 64) }
    { current-stage-id: uint }
)

;; Ownership transfer records
(define-map ownership-transfers
    { product-id: (string-ascii 64), transfer-id: uint }
    {
        from-owner: principal,
        to-owner: principal,
        timestamp: uint,
        transfer-reason: (string-ascii 128)
    }
)

;; Transfer counter for each product
(define-map product-transfer-counter
    { product-id: (string-ascii 64) }
    { transfer-count: uint }
)

;; Location tracking
(define-map location-updates
    { product-id: (string-ascii 64), location-id: uint }
    {
        location: (string-ascii 128),
        timestamp: uint,
        updated-by: principal,
        coordinates: (optional (string-ascii 64))
    }
)

;; Location counter for each product
(define-map product-location-counter
    { product-id: (string-ascii 64) }
    { location-count: uint }
)

;; Register a new batch
(define-public (register-batch 
    (batch-id (string-ascii 64))
    (batch-name (string-ascii 128))
    (origin-location (string-ascii 128))
    (total-products uint)
)
    (let ((current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
        (asserts! (> (len batch-id) u0) ERR_INVALID_INPUT)
        (asserts! (> (len batch-name) u0) ERR_INVALID_INPUT)
        (asserts! (> total-products u0) ERR_INVALID_INPUT)
        (asserts! (is-none (map-get? batches { batch-id: batch-id })) ERR_ALREADY_EXISTS)
        
        (map-set batches
            { batch-id: batch-id }
            {
                batch-name: batch-name,
                total-products: total-products,
                created-by: tx-sender,
                created-timestamp: current-timestamp,
                origin-location: origin-location,
                is-active: true
            }
        )
        (ok batch-id)
    )
)

;; Register a new product
(define-public (register-product
    (product-id (string-ascii 64))
    (batch-id (string-ascii 64))
    (product-name (string-ascii 128))
    (origin-location (string-ascii 128))
)
    (let ((current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))))
        (asserts! (> (len product-id) u0) ERR_INVALID_INPUT)
        (asserts! (> (len product-name) u0) ERR_INVALID_INPUT)
        (asserts! (is-some (map-get? batches { batch-id: batch-id })) ERR_BATCH_NOT_FOUND)
        (asserts! (is-none (map-get? products { product-id: product-id })) ERR_ALREADY_EXISTS)
        
        ;; Register the product
        (map-set products
            { product-id: product-id }
            {
                batch-id: batch-id,
                product-name: product-name,
                origin-location: origin-location,
                manufacturer: tx-sender,
                created-timestamp: current-timestamp,
                current-owner: tx-sender,
                current-location: origin-location,
                current-stage: "manufactured",
                is-active: true
            }
        )
        
        ;; Initialize stage counter
        (map-set product-stage-counter
            { product-id: product-id }
            { current-stage-id: u0 }
        )
        
        ;; Initialize transfer counter
        (map-set product-transfer-counter
            { product-id: product-id }
            { transfer-count: u0 }
        )
        
        ;; Initialize location counter
        (map-set product-location-counter
            { product-id: product-id }
            { location-count: u0 }
        )
        
        ;; Add initial journey stage
        (unwrap-panic (add-journey-stage product-id "manufactured" origin-location "Product manufactured at origin"))
        
        (ok product-id)
    )
)

;; Add a journey stage for a product
(define-public (add-journey-stage
    (product-id (string-ascii 64))
    (stage-name (string-ascii 64))
    (location (string-ascii 128))
    (notes (string-ascii 256))
)
    (let (
        (product-data (unwrap! (map-get? products { product-id: product-id }) ERR_PRODUCT_NOT_FOUND))
        (current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (current-stage-data (default-to { current-stage-id: u0 } (map-get? product-stage-counter { product-id: product-id })))
        (new-stage-id (+ (get current-stage-id current-stage-data) u1))
    )
        (asserts! (or (is-eq tx-sender (get current-owner product-data)) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (> (len stage-name) u0) ERR_INVALID_INPUT)
        
        ;; Add journey stage
        (map-set product-journey
            { product-id: product-id, stage-id: new-stage-id }
            {
                stage-name: stage-name,
                location: location,
                handler: tx-sender,
                timestamp: current-timestamp,
                notes: notes
            }
        )
        
        ;; Update stage counter
        (map-set product-stage-counter
            { product-id: product-id }
            { current-stage-id: new-stage-id }
        )
        
        ;; Update product current stage and location
        (map-set products
            { product-id: product-id }
            (merge product-data {
                current-location: location,
                current-stage: stage-name
            })
        )
        
        (ok new-stage-id)
    )
)

;; Transfer ownership of a product
(define-public (transfer-ownership
    (product-id (string-ascii 64))
    (new-owner principal)
    (transfer-reason (string-ascii 128))
)
    (let (
        (product-data (unwrap! (map-get? products { product-id: product-id }) ERR_PRODUCT_NOT_FOUND))
        (current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (transfer-data (default-to { transfer-count: u0 } (map-get? product-transfer-counter { product-id: product-id })))
        (new-transfer-id (+ (get transfer-count transfer-data) u1))
    )
        (asserts! (is-eq tx-sender (get current-owner product-data)) ERR_UNAUTHORIZED)
        (asserts! (not (is-eq tx-sender new-owner)) ERR_INVALID_INPUT)
        
        ;; Record ownership transfer
        (map-set ownership-transfers
            { product-id: product-id, transfer-id: new-transfer-id }
            {
                from-owner: tx-sender,
                to-owner: new-owner,
                timestamp: current-timestamp,
                transfer-reason: transfer-reason
            }
        )
        
        ;; Update transfer counter
        (map-set product-transfer-counter
            { product-id: product-id }
            { transfer-count: new-transfer-id }
        )
        
        ;; Update product ownership
        (map-set products
            { product-id: product-id }
            (merge product-data { current-owner: new-owner })
        )
        
        ;; Add journey stage for ownership transfer
        (unwrap-panic (add-journey-stage product-id "ownership-transfer" (get current-location product-data) transfer-reason))
        
        (ok new-transfer-id)
    )
)

;; Update product location
(define-public (update-location
    (product-id (string-ascii 64))
    (new-location (string-ascii 128))
    (coordinates (optional (string-ascii 64)))
)
    (let (
        (product-data (unwrap! (map-get? products { product-id: product-id }) ERR_PRODUCT_NOT_FOUND))
        (current-timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (location-data (default-to { location-count: u0 } (map-get? product-location-counter { product-id: product-id })))
        (new-location-id (+ (get location-count location-data) u1))
    )
        (asserts! (or (is-eq tx-sender (get current-owner product-data)) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (> (len new-location) u0) ERR_INVALID_INPUT)
        
        ;; Record location update
        (map-set location-updates
            { product-id: product-id, location-id: new-location-id }
            {
                location: new-location,
                timestamp: current-timestamp,
                updated-by: tx-sender,
                coordinates: coordinates
            }
        )
        
        ;; Update location counter
        (map-set product-location-counter
            { product-id: product-id }
            { location-count: new-location-id }
        )
        
        ;; Update product location
        (map-set products
            { product-id: product-id }
            (merge product-data { current-location: new-location })
        )
        
        (ok new-location-id)
    )
)

;; Read-only functions

;; Get product information
(define-read-only (get-product (product-id (string-ascii 64)))
    (map-get? products { product-id: product-id })
)

;; Get batch information
(define-read-only (get-batch (batch-id (string-ascii 64)))
    (map-get? batches { batch-id: batch-id })
)

;; Get journey stage
(define-read-only (get-journey-stage (product-id (string-ascii 64)) (stage-id uint))
    (map-get? product-journey { product-id: product-id, stage-id: stage-id })
)

;; Get current stage count for a product
(define-read-only (get-stage-count (product-id (string-ascii 64)))
    (default-to { current-stage-id: u0 } (map-get? product-stage-counter { product-id: product-id }))
)

;; Get ownership transfer record
(define-read-only (get-ownership-transfer (product-id (string-ascii 64)) (transfer-id uint))
    (map-get? ownership-transfers { product-id: product-id, transfer-id: transfer-id })
)

;; Get transfer count for a product
(define-read-only (get-transfer-count (product-id (string-ascii 64)))
    (default-to { transfer-count: u0 } (map-get? product-transfer-counter { product-id: product-id }))
)

;; Get location update record
(define-read-only (get-location-update (product-id (string-ascii 64)) (location-id uint))
    (map-get? location-updates { product-id: product-id, location-id: location-id })
)

;; Get location count for a product
(define-read-only (get-location-count (product-id (string-ascii 64)))
    (default-to { location-count: u0 } (map-get? product-location-counter { product-id: product-id }))
)
