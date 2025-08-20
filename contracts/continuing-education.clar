;; Continuing Education Management Contract
;; Tracks CE requirements, credits, and compliance

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u400))
(define-constant ERR-NOT-FOUND (err u401))
(define-constant ERR-INVALID-INPUT (err u402))
(define-constant ERR-INSUFFICIENT-CREDITS (err u403))
(define-constant ERR-PROVIDER-NOT-APPROVED (err u404))

;; Data Variables
(define-data-var next-credit-id uint u1)
(define-data-var next-provider-id uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)

;; Data Maps
(define-map ce-requirements (string-ascii 50) {
  credits-per-period: uint,
  period-length: uint,
  grace-period: uint,
  active: bool
})

(define-map ce-providers uint {
  name: (string-ascii 100),
  contact-info: (string-ascii 200),
  approval-date: uint,
  expiry-date: uint,
  status: (string-ascii 20),
  approved-categories: (list 10 (string-ascii 50))
})

(define-map ce-credits uint {
  holder: principal,
  provider-id: uint,
  credits: uint,
  completion-date: uint,
  certification-type: (string-ascii 50),
  category: (string-ascii 50),
  verified: bool,
  verifier: (optional principal)
})

(define-map holder-credits principal (list 100 uint))
(define-map compliance-status principal {
  certification-type: (string-ascii 50),
  current-period-start: uint,
  credits-earned: uint,
  credits-required: uint,
  compliance-status: (string-ascii 20),
  next-deadline: uint
})

;; Authorization Functions
(define-private (is-contract-admin (user principal))
  (is-eq user (var-get contract-admin)))

;; Public Functions
(define-public (set-ce-requirements (cert-type (string-ascii 50)) (credits-per-period uint) (period-length uint) (grace-period uint))
  (begin
    (asserts! (is-contract-admin tx-sender) ERR-UNAUTHORIZED)
    (asserts! (> credits-per-period u0) ERR-INVALID-INPUT)
    (asserts! (> period-length u0) ERR-INVALID-INPUT)
    (ok (map-set ce-requirements cert-type {
      credits-per-period: credits-per-period,
      period-length: period-length,
      grace-period: grace-period,
      active: true
    }))))

(define-public (register-ce-provider (name (string-ascii 100)) (contact-info (string-ascii 200)) (approved-categories (list 10 (string-ascii 50))))
  (let ((provider-id (var-get next-provider-id)))
    (begin
      (asserts! (is-contract-admin tx-sender) ERR-UNAUTHORIZED)
      (map-set ce-providers provider-id {
        name: name,
        contact-info: contact-info,
        approval-date: block-height,
        expiry-date: (+ block-height u52560), ;; 1 year
        status: "approved",
        approved-categories: approved-categories
      })
      (var-set next-provider-id (+ provider-id u1))
      (ok provider-id))))

(define-public (record-ce-credits (holder principal) (provider-id uint) (credits uint) (completion-date uint) (cert-type (string-ascii 50)) (category (string-ascii 50)))
  (let ((credit-id (var-get next-credit-id)))
    (begin
      (asserts! (is-provider-approved provider-id) ERR-PROVIDER-NOT-APPROVED)
      (asserts! (> credits u0) ERR-INVALID-INPUT)
      (asserts! (<= completion-date block-height) ERR-INVALID-INPUT)
      (map-set ce-credits credit-id {
        holder: holder,
        provider-id: provider-id,
        credits: credits,
        completion-date: completion-date,
        certification-type: cert-type,
        category: category,
        verified: false,
        verifier: none
      })
      (update-holder-credits holder credit-id)
      (var-set next-credit-id (+ credit-id u1))
      (ok credit-id))))

(define-public (verify-ce-credits (credit-id uint))
  (match (map-get? ce-credits credit-id)
    credit-data
    (begin
      (asserts! (is-contract-admin tx-sender) ERR-UNAUTHORIZED)
      (map-set ce-credits credit-id (merge credit-data {
        verified: true,
        verifier: (some tx-sender)
      }))
      (update-compliance-status (get holder credit-data) (get certification-type credit-data) (get credits credit-data))
      (ok true))
    ERR-NOT-FOUND))

(define-public (check-compliance (holder principal) (cert-type (string-ascii 50)))
  (match (map-get? ce-requirements cert-type)
    req-data
    (let ((current-credits (get-verified-credits-for-period holder cert-type))
          (required-credits (get credits-per-period req-data)))
      (begin
        (map-set compliance-status holder {
          certification-type: cert-type,
          current-period-start: block-height,
          credits-earned: current-credits,
          credits-required: required-credits,
          compliance-status: (if (>= current-credits required-credits) "compliant" "non-compliant"),
          next-deadline: (+ block-height (get period-length req-data))
        })
        (ok (>= current-credits required-credits))))
    ERR-NOT-FOUND))

;; Private Helper Functions
(define-private (is-provider-approved (provider-id uint))
  (match (map-get? ce-providers provider-id)
    provider-data
    (and
      (is-eq (get status provider-data) "approved")
      (> (get expiry-date provider-data) block-height))
    false))

(define-private (update-holder-credits (holder principal) (credit-id uint))
  (let ((current-credits (default-to (list) (map-get? holder-credits holder))))
    (map-set holder-credits holder (unwrap-panic (as-max-len? (append current-credits credit-id) u100)))))

(define-private (get-verified-credits-for-period (holder principal) (cert-type (string-ascii 50)))
  ;; Simplified calculation - in practice would sum verified credits for current period
  u0)

(define-private (update-compliance-status (holder principal) (cert-type (string-ascii 50)) (new-credits uint))
  (match (map-get? compliance-status holder)
    status-data
    (if (is-eq (get certification-type status-data) cert-type)
      (map-set compliance-status holder (merge status-data {
        credits-earned: (+ (get credits-earned status-data) new-credits)
      }))
      true)
    true))

;; Read-only Functions
(define-read-only (get-ce-requirements (cert-type (string-ascii 50)))
  (map-get? ce-requirements cert-type))

(define-read-only (get-ce-provider (provider-id uint))
  (map-get? ce-providers provider-id))

(define-read-only (get-ce-credits (credit-id uint))
  (map-get? ce-credits credit-id))

(define-read-only (get-holder-credits (holder principal))
  (default-to (list) (map-get? holder-credits holder)))

(define-read-only (get-compliance-status (holder principal))
  (map-get? compliance-status holder))
