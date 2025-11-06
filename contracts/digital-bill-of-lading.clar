;; title: digital-bill-of-lading
;; version: 1.0.0
;; summary: Digital bills of lading for maritime shipping
;; description: Issues electronic bills of lading with multi-party signatures,
;;              tracks document custody transfers, enables letter of credit automation,
;;              and manages customs clearance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-already-endorsed (err u104))
(define-constant err-not-current-holder (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-missing-endorsement (err u107))

;; Data Variables
(define-data-var bl-id-nonce uint u0)
(define-data-var lc-id-nonce uint u0)
(define-data-var custody-id-nonce uint u0)

;; Data Maps

;; Bill of Lading documents
(define-map bills-of-lading
  { bl-id: uint }
  {
    carrier: principal,
    shipper: principal,
    consignee: principal,
    notify-party: principal,
    vessel-name: (string-ascii 100),
    voyage-number: (string-ascii 50),
    port-of-loading: (string-ascii 100),
    port-of-discharge: (string-ascii 100),
    cargo-description: (string-ascii 500),
    container-numbers: (string-ascii 200),
    gross-weight: uint,
    number-of-packages: uint,
    freight-terms: (string-ascii 50),
    date-of-shipment: uint,
    document-hash: (buff 32),
    status: (string-ascii 20),
    current-holder: principal,
    issued-at: uint
  }
)

;; Document endorsements
(define-map endorsements
  { bl-id: uint, endorser: principal }
  {
    endorsed: bool,
    endorsement-date: uint,
    signature-hash: (buff 32),
    remarks: (string-ascii 200)
  }
)

;; Custody transfer records
(define-map custody-transfers
  { custody-id: uint }
  {
    bl-id: uint,
    from-party: principal,
    to-party: principal,
    transfer-type: (string-ascii 50),
    transfer-date: uint,
    location: (string-ascii 200),
    verified: bool
  }
)

;; Letter of Credit linkages
(define-map letters-of-credit
  { lc-id: uint }
  {
    bl-id: uint,
    issuing-bank: principal,
    advising-bank: principal,
    beneficiary: principal,
    applicant: principal,
    lc-number: (string-ascii 50),
    lc-amount: uint,
    currency: (string-ascii 10),
    expiry-date: uint,
    status: (string-ascii 20),
    created-at: uint
  }
)

;; Customs clearance records
(define-map customs-clearances
  { bl-id: uint }
  {
    customs-authority: principal,
    clearance-number: (string-ascii 100),
    clearance-date: uint,
    port-of-entry: (string-ascii 100),
    duties-paid: uint,
    tariff-code: (string-ascii 50),
    clearance-status: (string-ascii 20),
    inspector: principal
  }
)

;; Participant registry
(define-map participants
  { participant: principal }
  {
    entity-name: (string-ascii 100),
    entity-type: (string-ascii 50),
    registration-number: (string-ascii 100),
    verified: bool,
    registered-at: uint
  }
)

;; Document access control
(define-map document-access
  { bl-id: uint, accessor: principal }
  { has-access: bool, access-level: (string-ascii 20) }
)

;; Endorsement counters
(define-map endorsement-counts
  { bl-id: uint }
  { count: uint, required: uint }
)

;; Public Functions

;; Register a participant
(define-public (register-participant
    (entity-name (string-ascii 100))
    (entity-type (string-ascii 50))
    (registration-number (string-ascii 100)))
  (begin
    (asserts! (> (len entity-name) u0) err-invalid-data)
    (asserts! (> (len entity-type) u0) err-invalid-data)
    
    (map-set participants
      { participant: tx-sender }
      {
        entity-name: entity-name,
        entity-type: entity-type,
        registration-number: registration-number,
        verified: false,
        registered-at: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Issue a bill of lading
(define-public (issue-bill-of-lading
    (shipper principal)
    (consignee principal)
    (notify-party principal)
    (vessel-name (string-ascii 100))
    (voyage-number (string-ascii 50))
    (port-of-loading (string-ascii 100))
    (port-of-discharge (string-ascii 100))
    (cargo-description (string-ascii 500))
    (container-numbers (string-ascii 200))
    (gross-weight uint)
    (number-of-packages uint)
    (freight-terms (string-ascii 50))
    (date-of-shipment uint)
    (document-hash (buff 32)))
  (let
    (
      (new-bl-id (+ (var-get bl-id-nonce) u1))
    )
    (asserts! (> (len vessel-name) u0) err-invalid-data)
    (asserts! (> gross-weight u0) err-invalid-data)
    (asserts! (> number-of-packages u0) err-invalid-data)
    
    (map-set bills-of-lading
      { bl-id: new-bl-id }
      {
        carrier: tx-sender,
        shipper: shipper,
        consignee: consignee,
        notify-party: notify-party,
        vessel-name: vessel-name,
        voyage-number: voyage-number,
        port-of-loading: port-of-loading,
        port-of-discharge: port-of-discharge,
        cargo-description: cargo-description,
        container-numbers: container-numbers,
        gross-weight: gross-weight,
        number-of-packages: number-of-packages,
        freight-terms: freight-terms,
        date-of-shipment: date-of-shipment,
        document-hash: document-hash,
        status: "issued",
        current-holder: shipper,
        issued-at: stacks-block-height
      }
    )
    
    (map-set endorsement-counts
      { bl-id: new-bl-id }
      { count: u0, required: u2 }
    )
    
    (map-set document-access
      { bl-id: new-bl-id, accessor: shipper }
      { has-access: true, access-level: "full" }
    )
    
    (map-set document-access
      { bl-id: new-bl-id, accessor: consignee }
      { has-access: true, access-level: "read" }
    )
    
    (var-set bl-id-nonce new-bl-id)
    (ok new-bl-id)
  )
)

;; Endorse a bill of lading
(define-public (endorse-document
    (bl-id uint)
    (signature-hash (buff 32))
    (remarks (string-ascii 200)))
  (let
    (
      (bl-data (unwrap! (map-get? bills-of-lading { bl-id: bl-id }) err-not-found))
      (counts (unwrap! (map-get? endorsement-counts { bl-id: bl-id }) err-not-found))
      (existing-endorsement (map-get? endorsements { bl-id: bl-id, endorser: tx-sender }))
    )
    (asserts! 
      (or 
        (is-eq tx-sender (get shipper bl-data))
        (is-eq tx-sender (get consignee bl-data))
        (is-eq tx-sender (get carrier bl-data))
      )
      err-unauthorized
    )
    
    (asserts! (is-none existing-endorsement) err-already-endorsed)
    
    (map-set endorsements
      { bl-id: bl-id, endorser: tx-sender }
      {
        endorsed: true,
        endorsement-date: stacks-block-height,
        signature-hash: signature-hash,
        remarks: remarks
      }
    )
    
    (map-set endorsement-counts
      { bl-id: bl-id }
      { count: (+ (get count counts) u1), required: (get required counts) }
    )
    
    (ok true)
  )
)

;; Transfer custody of document
(define-public (transfer-custody
    (bl-id uint)
    (to-party principal)
    (transfer-type (string-ascii 50))
    (location (string-ascii 200)))
  (let
    (
      (new-custody-id (+ (var-get custody-id-nonce) u1))
      (bl-data (unwrap! (map-get? bills-of-lading { bl-id: bl-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get current-holder bl-data)) err-not-current-holder)
    (asserts! (> (len transfer-type) u0) err-invalid-data)
    
    (map-set custody-transfers
      { custody-id: new-custody-id }
      {
        bl-id: bl-id,
        from-party: tx-sender,
        to-party: to-party,
        transfer-type: transfer-type,
        transfer-date: stacks-block-height,
        location: location,
        verified: false
      }
    )
    
    (map-set bills-of-lading
      { bl-id: bl-id }
      (merge bl-data { current-holder: to-party })
    )
    
    (map-set document-access
      { bl-id: bl-id, accessor: to-party }
      { has-access: true, access-level: "full" }
    )
    
    (var-set custody-id-nonce new-custody-id)
    (ok new-custody-id)
  )
)

;; Link letter of credit
(define-public (link-letter-of-credit
    (bl-id uint)
    (issuing-bank principal)
    (advising-bank principal)
    (beneficiary principal)
    (applicant principal)
    (lc-number (string-ascii 50))
    (lc-amount uint)
    (currency (string-ascii 10))
    (expiry-date uint))
  (let
    (
      (new-lc-id (+ (var-get lc-id-nonce) u1))
      (bl-data (unwrap! (map-get? bills-of-lading { bl-id: bl-id }) err-not-found))
    )
    (asserts! 
      (or
        (is-eq tx-sender issuing-bank)
        (is-eq tx-sender (get carrier bl-data))
      )
      err-unauthorized
    )
    (asserts! (> lc-amount u0) err-invalid-data)
    (asserts! (> (len lc-number) u0) err-invalid-data)
    
    (map-set letters-of-credit
      { lc-id: new-lc-id }
      {
        bl-id: bl-id,
        issuing-bank: issuing-bank,
        advising-bank: advising-bank,
        beneficiary: beneficiary,
        applicant: applicant,
        lc-number: lc-number,
        lc-amount: lc-amount,
        currency: currency,
        expiry-date: expiry-date,
        status: "active",
        created-at: stacks-block-height
      }
    )
    
    (var-set lc-id-nonce new-lc-id)
    (ok new-lc-id)
  )
)

;; Record customs clearance
(define-public (record-customs-clearance
    (bl-id uint)
    (clearance-number (string-ascii 100))
    (port-of-entry (string-ascii 100))
    (duties-paid uint)
    (tariff-code (string-ascii 50)))
  (let
    (
      (bl-data (unwrap! (map-get? bills-of-lading { bl-id: bl-id }) err-not-found))
    )
    (asserts! (> (len clearance-number) u0) err-invalid-data)
    (asserts! (> (len port-of-entry) u0) err-invalid-data)
    
    (map-set customs-clearances
      { bl-id: bl-id }
      {
        customs-authority: tx-sender,
        clearance-number: clearance-number,
        clearance-date: stacks-block-height,
        port-of-entry: port-of-entry,
        duties-paid: duties-paid,
        tariff-code: tariff-code,
        clearance-status: "cleared",
        inspector: tx-sender
      }
    )
    
    (map-set bills-of-lading
      { bl-id: bl-id }
      (merge bl-data { status: "cleared" })
    )
    
    (ok true)
  )
)

;; Update document status
(define-public (update-document-status (bl-id uint) (new-status (string-ascii 20)))
  (let
    (
      (bl-data (unwrap! (map-get? bills-of-lading { bl-id: bl-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get carrier bl-data)) err-unauthorized)
    (asserts! (> (len new-status) u0) err-invalid-data)
    
    (map-set bills-of-lading
      { bl-id: bl-id }
      (merge bl-data { status: new-status })
    )
    
    (ok true)
  )
)

;; Verify participant
(define-public (verify-participant (participant principal))
  (let
    (
      (participant-data (unwrap! (map-get? participants { participant: participant }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set participants
      { participant: participant }
      (merge participant-data { verified: true })
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get bill of lading details
(define-read-only (get-bill-of-lading (bl-id uint))
  (ok (map-get? bills-of-lading { bl-id: bl-id }))
)

;; Get endorsement details
(define-read-only (get-endorsement (bl-id uint) (endorser principal))
  (ok (map-get? endorsements { bl-id: bl-id, endorser: endorser }))
)

;; Get custody transfer
(define-read-only (get-custody-transfer (custody-id uint))
  (ok (map-get? custody-transfers { custody-id: custody-id }))
)

;; Get letter of credit
(define-read-only (get-letter-of-credit (lc-id uint))
  (ok (map-get? letters-of-credit { lc-id: lc-id }))
)

;; Get customs clearance
(define-read-only (get-customs-clearance (bl-id uint))
  (ok (map-get? customs-clearances { bl-id: bl-id }))
)

;; Get participant info
(define-read-only (get-participant (participant principal))
  (ok (map-get? participants { participant: participant }))
)

;; Verify document authenticity
(define-read-only (verify-authenticity (bl-id uint) (provided-hash (buff 32)))
  (match (map-get? bills-of-lading { bl-id: bl-id })
    bl-data (ok (is-eq (get document-hash bl-data) provided-hash))
    err-not-found
  )
)

;; Get document history summary
(define-read-only (get-document-history (bl-id uint))
  (let
    (
      (bl-data (unwrap! (map-get? bills-of-lading { bl-id: bl-id }) err-not-found))
      (endorsement-data (unwrap! (map-get? endorsement-counts { bl-id: bl-id }) err-not-found))
    )
    (ok {
      bl-id: bl-id,
      status: (get status bl-data),
      current-holder: (get current-holder bl-data),
      endorsement-count: (get count endorsement-data),
      vessel: (get vessel-name bl-data),
      issued-at: (get issued-at bl-data)
    })
  )
)

;; Check document access
(define-read-only (has-document-access (bl-id uint) (accessor principal))
  (match (map-get? document-access { bl-id: bl-id, accessor: accessor })
    access-data (ok (get has-access access-data))
    (ok false)
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  (ok {
    total-bills: (var-get bl-id-nonce),
    total-lcs: (var-get lc-id-nonce),
    total-transfers: (var-get custody-id-nonce)
  })
)

