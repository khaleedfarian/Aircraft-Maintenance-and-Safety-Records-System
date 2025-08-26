;; Aircraft Registry Smart Contract
;; Manages aircraft registration, ownership, and basic aircraft data

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-AIRCRAFT-EXISTS (err u101))
(define-constant ERR-AIRCRAFT-NOT-FOUND (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-NOT-OWNER (err u104))
(define-constant ERR-INVALID-STATUS (err u105))

;; Data Variables
(define-data-var next-aircraft-id uint u1)

;; Data Maps
(define-map aircraft-registry
  { aircraft-id: uint }
  {
    registration: (string-ascii 10),
    make: (string-ascii 50),
    model: (string-ascii 50),
    year: uint,
    owner: principal,
    status: (string-ascii 20),
    total-hours: uint,
    last-inspection: uint,
    created-at: uint,
    updated-at: uint
  }
)

(define-map registration-to-id
  { registration: (string-ascii 10) }
  { aircraft-id: uint }
)

(define-map owner-aircraft-count
  { owner: principal }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-aircraft (aircraft-id uint))
  (map-get? aircraft-registry { aircraft-id: aircraft-id })
)

(define-read-only (get-aircraft-by-registration (registration (string-ascii 10)))
  (match (map-get? registration-to-id { registration: registration })
    aircraft-data (get-aircraft (get aircraft-id aircraft-data))
    none
  )
)

(define-read-only (get-owner-aircraft-count (owner principal))
  (default-to u0 (get count (map-get? owner-aircraft-count { owner: owner })))
)

(define-read-only (is-aircraft-owner (aircraft-id uint) (user principal))
  (match (get-aircraft aircraft-id)
    aircraft-data (is-eq (get owner aircraft-data) user)
    false
  )
)

(define-read-only (get-aircraft-status (aircraft-id uint))
  (match (get-aircraft aircraft-id)
    aircraft-data (some (get status aircraft-data))
    none
  )
)

(define-read-only (get-total-aircraft-hours (aircraft-id uint))
  (match (get-aircraft aircraft-id)
    aircraft-data (some (get total-hours aircraft-data))
    none
  )
)

(define-read-only (is-valid-status (status (string-ascii 20)))
  (or
    (is-eq status "active")
    (or
      (is-eq status "maintenance")
      (or
        (is-eq status "retired")
        (is-eq status "grounded")
      )
    )
  )
)

;; Public functions

(define-public (register-aircraft
  (registration (string-ascii 10))
  (make (string-ascii 50))
  (model (string-ascii 50))
  (year uint)
  (owner principal)
)
  (let
    (
      (aircraft-id (var-get next-aircraft-id))
      ;; removed stacks-block-height dependency, using simple counter
      (current-time aircraft-id)
    )
    ;; Validate inputs
    (asserts! (> (len registration) u0) ERR-INVALID-INPUT)
    (asserts! (> (len make) u0) ERR-INVALID-INPUT)
    (asserts! (> (len model) u0) ERR-INVALID-INPUT)
    (asserts! (> year u1900) ERR-INVALID-INPUT)
    (asserts! (< year u2100) ERR-INVALID-INPUT)

    ;; Check if registration already exists
    (asserts! (is-none (map-get? registration-to-id { registration: registration })) ERR-AIRCRAFT-EXISTS)

    ;; Register aircraft
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      {
        registration: registration,
        make: make,
        model: model,
        year: year,
        owner: owner,
        status: "active",
        total-hours: u0,
        last-inspection: u0,
        created-at: current-time,
        updated-at: current-time
      }
    )

    ;; Map registration to ID
    (map-set registration-to-id
      { registration: registration }
      { aircraft-id: aircraft-id }
    )

    ;; Update owner aircraft count
    (let ((current-count (get-owner-aircraft-count owner)))
      (map-set owner-aircraft-count
        { owner: owner }
        { count: (+ current-count u1) }
      )
    )

    ;; Increment next aircraft ID
    (var-set next-aircraft-id (+ aircraft-id u1))

    (ok aircraft-id)
  )
)

(define-public (transfer-ownership (aircraft-id uint) (new-owner principal))
  (let
    (
      (aircraft-data (unwrap! (get-aircraft aircraft-id) ERR-AIRCRAFT-NOT-FOUND))
      (current-owner (get owner aircraft-data))
      ;; removed stacks-block-height dependency, using aircraft-id as timestamp
      (current-time aircraft-id)
    )
    ;; Only current owner can transfer
    (asserts! (is-eq tx-sender current-owner) ERR-NOT-OWNER)

    ;; Update aircraft owner
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      (merge aircraft-data {
        owner: new-owner,
        updated-at: current-time
      })
    )

    ;; Update old owner count
    (let ((old-count (get-owner-aircraft-count current-owner)))
      (map-set owner-aircraft-count
        { owner: current-owner }
        { count: (- old-count u1) }
      )
    )

    ;; Update new owner count
    (let ((new-count (get-owner-aircraft-count new-owner)))
      (map-set owner-aircraft-count
        { owner: new-owner }
        { count: (+ new-count u1) }
      )
    )

    (ok true)
  )
)

(define-public (update-aircraft-status (aircraft-id uint) (new-status (string-ascii 20)))
  (let
    (
      (aircraft-data (unwrap! (get-aircraft aircraft-id) ERR-AIRCRAFT-NOT-FOUND))
      ;; removed stacks-block-height dependency, using aircraft-id as timestamp
      (current-time aircraft-id)
    )
    ;; Only owner can update status
    (asserts! (is-eq tx-sender (get owner aircraft-data)) ERR-NOT-OWNER)

    ;; Validate status
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)

    ;; Update aircraft status
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      (merge aircraft-data {
        status: new-status,
        updated-at: current-time
      })
    )

    (ok true)
  )
)

(define-public (update-flight-hours (aircraft-id uint) (additional-hours uint))
  (let
    (
      (aircraft-data (unwrap! (get-aircraft aircraft-id) ERR-AIRCRAFT-NOT-FOUND))
      ;; removed stacks-block-height dependency, using aircraft-id as timestamp
      (current-time aircraft-id)
    )
    ;; Only owner can update hours
    (asserts! (is-eq tx-sender (get owner aircraft-data)) ERR-NOT-OWNER)

    ;; Validate input
    (asserts! (> additional-hours u0) ERR-INVALID-INPUT)

    ;; Update total hours
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      (merge aircraft-data {
        total-hours: (+ (get total-hours aircraft-data) additional-hours),
        updated-at: current-time
      })
    )

    (ok (+ (get total-hours aircraft-data) additional-hours))
  )
)

(define-public (update-last-inspection (aircraft-id uint) (inspection-time uint))
  (let
    (
      (aircraft-data (unwrap! (get-aircraft aircraft-id) ERR-AIRCRAFT-NOT-FOUND))
      ;; removed stacks-block-height dependency, using aircraft-id as timestamp
      (current-time aircraft-id)
    )
    ;; Only owner can update inspection time
    (asserts! (is-eq tx-sender (get owner aircraft-data)) ERR-NOT-OWNER)

    ;; Validate inspection time
    (asserts! (> inspection-time u0) ERR-INVALID-INPUT)

    ;; Update last inspection
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      (merge aircraft-data {
        last-inspection: inspection-time,
        updated-at: current-time
      })
    )

    (ok true)
  )
)

(define-public (retire-aircraft (aircraft-id uint))
  (let
    (
      (aircraft-data (unwrap! (get-aircraft aircraft-id) ERR-AIRCRAFT-NOT-FOUND))
      ;; removed stacks-block-height dependency, using aircraft-id as timestamp
      (current-time aircraft-id)
    )
    ;; Only owner can retire aircraft
    (asserts! (is-eq tx-sender (get owner aircraft-data)) ERR-NOT-OWNER)

    ;; Update aircraft status to retired
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      (merge aircraft-data {
        status: "retired",
        updated-at: current-time
      })
    )

    (ok true)
  )
)

;; Admin functions (only contract owner)

(define-public (emergency-update-aircraft
  (aircraft-id uint)
  (registration (string-ascii 10))
  (make (string-ascii 50))
  (model (string-ascii 50))
  (year uint)
  (owner principal)
  (status (string-ascii 20))
)
  (let
    (
      (aircraft-data (unwrap! (get-aircraft aircraft-id) ERR-AIRCRAFT-NOT-FOUND))
      ;; removed stacks-block-height dependency, using aircraft-id as timestamp
      (current-time aircraft-id)
    )
    ;; Only contract owner can perform emergency updates
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    ;; Validate inputs
    (asserts! (> (len registration) u0) ERR-INVALID-INPUT)
    (asserts! (> (len make) u0) ERR-INVALID-INPUT)
    (asserts! (> (len model) u0) ERR-INVALID-INPUT)
    (asserts! (> year u1900) ERR-INVALID-INPUT)
    (asserts! (< year u2100) ERR-INVALID-INPUT)
    (asserts! (is-valid-status status) ERR-INVALID-STATUS)

    ;; Update aircraft data
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      (merge aircraft-data {
        registration: registration,
        make: make,
        model: model,
        year: year,
        owner: owner,
        status: status,
        updated-at: current-time
      })
    )

    (ok true)
  )
)

;; Initialize contract
(begin
  (print "Aircraft Registry Contract Deployed")
)
