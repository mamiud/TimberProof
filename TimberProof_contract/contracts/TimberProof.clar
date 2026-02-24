;; TimberProof - NFT Certificates for Timber Batches
;; Anchors on-chain origin verification and sustainable forestry compliance data.

;; ============================================================
;; SIP-009 NFT Trait
;; ============================================================
(define-trait nft-trait
  (
    (get-last-token-id () (response uint uint))
    (get-token-uri (uint) (response (optional (string-ascii 256)) uint))
    (get-owner (uint) (response (optional principal) uint))
    (transfer (uint principal principal) (response bool uint))
  )
)

;; ============================================================
;; Constants
;; ============================================================
(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-AUTHORIZED        (err u101))
(define-constant ERR-TOKEN-NOT-FOUND       (err u102))
(define-constant ERR-ALREADY-EXISTS        (err u103))
(define-constant ERR-INVALID-PARAMS        (err u104))
(define-constant ERR-TRANSFER-FAILED       (err u105))
(define-constant ERR-AUDITOR-EXISTS        (err u106))
(define-constant ERR-AUDITOR-NOT-FOUND     (err u107))
(define-constant ERR-BATCH-SUSPENDED       (err u108))
(define-constant ERR-ALREADY-CERTIFIED     (err u109))
(define-constant ERR-NOT-SUSPENDED         (err u110))

;; Compliance status codes
(define-constant STATUS-PENDING    u0)
(define-constant STATUS-CERTIFIED  u1)
(define-constant STATUS-SUSPENDED  u2)
(define-constant STATUS-REVOKED    u3)

;; ============================================================
;; NFT Definition
;; ============================================================
(define-non-fungible-token timber-certificate uint)

;; ============================================================
;; Data Variables
;; ============================================================
(define-data-var last-token-id uint u0)
(define-data-var base-uri (string-ascii 128) "https://timberproof.io/metadata/")
(define-data-var contract-paused bool false)

;; ============================================================
;; Data Maps
;; ============================================================

;; Core timber batch data anchored to each NFT
(define-map timber-batches
  { token-id: uint }
  {
    origin-country:    (string-ascii 64),  ;; Country of origin
    forest-region:     (string-ascii 128), ;; Forest region / concession ID
    species:           (string-ascii 64),  ;; Tree species (common name)
    volume-m3:         uint,               ;; Volume in cubic metres (scaled x100 for 2 decimals)
    harvest-year:      uint,               ;; Year of harvest
    certification-std: (string-ascii 32),  ;; e.g. "FSC", "PEFC", "SFI"
    cert-reference:    (string-ascii 64),  ;; External certification reference number
    status:            uint,               ;; STATUS-PENDING / CERTIFIED / SUSPENDED / REVOKED
    minted-at:         uint,               ;; stacks-block-height at mint
    minted-by:         principal,          ;; address that minted (producer/forester)
    ipfs-doc-hash:     (string-ascii 128)  ;; IPFS CID of supporting documentation
  }
)

;; Auditor registry - authorised third-party certifiers
(define-map auditors
  { auditor: principal }
  {
    name:       (string-ascii 64),
    accredited: bool,
    added-at:   uint
  }
)

;; Certification events log (one per token, written by an auditor)
(define-map certifications
  { token-id: uint }
  {
    auditor:      principal,
    notes:        (string-ascii 256),
    certified-at: uint
  }
)

;; Suspension records
(define-map suspensions
  { token-id: uint }
  {
    suspended-by: principal,
    reason:       (string-ascii 256),
    suspended-at: uint
  }
)

;; Token URI overrides (optional per-token)
(define-map token-uri-overrides
  { token-id: uint }
  { uri: (string-ascii 256) }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-auditor (addr principal))
  (match (map-get? auditors { auditor: addr })
    entry (get accredited entry)
    false
  )
)

(define-private (token-exists (token-id uint))
  (is-some (map-get? timber-batches { token-id: token-id }))
)

(define-private (assert-not-paused)
  (if (var-get contract-paused)
    (err u199)
    (ok true)
  )
)

;; ============================================================
;; Auditor Management (owner only)
;; ============================================================

(define-public (add-auditor (auditor principal) (name (string-ascii 64)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? auditors { auditor: auditor })) ERR-AUDITOR-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (map-set auditors
      { auditor: auditor }
      { name: name, accredited: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (revoke-auditor (auditor principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (is-some (map-get? auditors { auditor: auditor })) ERR-AUDITOR-NOT-FOUND)
    (map-set auditors
      { auditor: auditor }
      (merge (unwrap-panic (map-get? auditors { auditor: auditor }))
             { accredited: false })
    )
    (ok true)
  )
)

;; ============================================================
;; Minting - Producer / Forester
;; ============================================================

(define-public (mint-timber-certificate
    (origin-country    (string-ascii 64))
    (forest-region     (string-ascii 128))
    (species           (string-ascii 64))
    (volume-m3         uint)
    (harvest-year      uint)
    (certification-std (string-ascii 32))
    (cert-reference    (string-ascii 64))
    (ipfs-doc-hash     (string-ascii 128))
  )
  (let
    (
      (new-id (+ (var-get last-token-id) u1))
    )
    (try! (assert-not-paused))
    (asserts! (> (len origin-country) u0)    ERR-INVALID-PARAMS)
    (asserts! (> (len forest-region) u0)     ERR-INVALID-PARAMS)
    (asserts! (> (len species) u0)           ERR-INVALID-PARAMS)
    (asserts! (> volume-m3 u0)               ERR-INVALID-PARAMS)
    (asserts! (>= harvest-year u1900)        ERR-INVALID-PARAMS)
    (asserts! (> (len certification-std) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len ipfs-doc-hash) u0)     ERR-INVALID-PARAMS)

    ;; Mint NFT to caller
    (try! (nft-mint? timber-certificate new-id tx-sender))

    ;; Store batch data
    (map-set timber-batches
      { token-id: new-id }
      {
        origin-country:    origin-country,
        forest-region:     forest-region,
        species:           species,
        volume-m3:         volume-m3,
        harvest-year:      harvest-year,
        certification-std: certification-std,
        cert-reference:    cert-reference,
        status:            STATUS-PENDING,
        minted-at:         stacks-block-height,
        minted-by:         tx-sender,
        ipfs-doc-hash:     ipfs-doc-hash
      }
    )

    (var-set last-token-id new-id)
    (print { event: "timber-certificate-minted", token-id: new-id, minted-by: tx-sender })
    (ok new-id)
  )
)

;; ============================================================
;; Certification - Auditor Action
;; ============================================================

(define-public (certify-batch (token-id uint) (notes (string-ascii 256)))
  (let
    (
      (batch (unwrap! (map-get? timber-batches { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
    )
    (try! (assert-not-paused))
    (asserts! (is-auditor tx-sender)                    ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status batch) STATUS-PENDING) ERR-ALREADY-CERTIFIED)

    ;; Update status to CERTIFIED
    (map-set timber-batches
      { token-id: token-id }
      (merge batch { status: STATUS-CERTIFIED })
    )

    ;; Record certification event
    (map-set certifications
      { token-id: token-id }
      { auditor: tx-sender, notes: notes, certified-at: stacks-block-height }
    )

    (print { event: "batch-certified", token-id: token-id, auditor: tx-sender })
    (ok true)
  )
)

;; ============================================================
;; Suspension - Auditor or Owner Action
;; ============================================================

(define-public (suspend-batch (token-id uint) (reason (string-ascii 256)))
  (let
    (
      (batch (unwrap! (map-get? timber-batches { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
    )
    (try! (assert-not-paused))
    (asserts! (or (is-auditor tx-sender) (is-contract-owner)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq (get status batch) STATUS-REVOKED))   ERR-BATCH-SUSPENDED)
    (asserts! (not (is-eq (get status batch) STATUS-SUSPENDED)) ERR-BATCH-SUSPENDED)

    (map-set timber-batches
      { token-id: token-id }
      (merge batch { status: STATUS-SUSPENDED })
    )

    (map-set suspensions
      { token-id: token-id }
      { suspended-by: tx-sender, reason: reason, suspended-at: stacks-block-height }
    )

    (print { event: "batch-suspended", token-id: token-id, suspended-by: tx-sender })
    (ok true)
  )
)

;; Lift a suspension (owner or authorised auditor)
(define-public (lift-suspension (token-id uint))
  (let
    (
      (batch (unwrap! (map-get? timber-batches { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
    )
    (asserts! (or (is-auditor tx-sender) (is-contract-owner)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status batch) STATUS-SUSPENDED)      ERR-NOT-SUSPENDED)

    (map-set timber-batches
      { token-id: token-id }
      (merge batch { status: STATUS-PENDING })
    )

    (print { event: "suspension-lifted", token-id: token-id, lifted-by: tx-sender })
    (ok true)
  )
)

;; ============================================================
;; Revocation - Owner Only (permanent)
;; ============================================================

(define-public (revoke-certificate (token-id uint))
  (let
    (
      (batch (unwrap! (map-get? timber-batches { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
    )
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (not (is-eq (get status batch) STATUS-REVOKED)) ERR-INVALID-PARAMS)

    (map-set timber-batches
      { token-id: token-id }
      (merge batch { status: STATUS-REVOKED })
    )

    (print { event: "certificate-revoked", token-id: token-id, revoked-by: tx-sender })
    (ok true)
  )
)

;; ============================================================
;; Update IPFS Documentation Hash (token owner only)
;; ============================================================

(define-public (update-ipfs-hash (token-id uint) (new-hash (string-ascii 128)))
  (let
    (
      (batch (unwrap! (map-get? timber-batches { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
      (owner (unwrap! (nft-get-owner? timber-certificate token-id)     ERR-TOKEN-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender owner)                              ERR-NOT-AUTHORIZED)
    (asserts! (> (len new-hash) u0)                                ERR-INVALID-PARAMS)
    (asserts! (not (is-eq (get status batch) STATUS-REVOKED))      ERR-INVALID-PARAMS)

    (map-set timber-batches
      { token-id: token-id }
      (merge batch { ipfs-doc-hash: new-hash })
    )

    (print { event: "ipfs-hash-updated", token-id: token-id, updated-by: tx-sender })
    (ok true)
  )
)

;; ============================================================
;; SIP-009 NFT Interface
;; ============================================================

(define-public (transfer (token-id uint) (sender principal) (recipient principal))
  (begin
    (try! (assert-not-paused))
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHORIZED)
    (asserts! (token-exists token-id)  ERR-TOKEN-NOT-FOUND)
    (let ((batch (unwrap-panic (map-get? timber-batches { token-id: token-id }))))
      (asserts! (not (is-eq (get status batch) STATUS-REVOKED)) ERR-BATCH-SUSPENDED)
    )
    (try! (nft-transfer? timber-certificate token-id sender recipient))
    (print { event: "certificate-transferred", token-id: token-id, from: sender, to: recipient })
    (ok true)
  )
)

(define-read-only (get-last-token-id)
  (ok (var-get last-token-id))
)

(define-read-only (get-token-uri (token-id uint))
  (match (map-get? token-uri-overrides { token-id: token-id })
    override (ok (some (get uri override)))
    (ok (some (concat (var-get base-uri)
                      (concat (uint-to-ascii token-id) ".json"))))
  )
)

(define-read-only (get-owner (token-id uint))
  (ok (nft-get-owner? timber-certificate token-id))
)

;; ============================================================
;; Read-Only Queries
;; ============================================================

(define-read-only (get-batch-data (token-id uint))
  (map-get? timber-batches { token-id: token-id })
)

(define-read-only (get-certification (token-id uint))
  (map-get? certifications { token-id: token-id })
)

(define-read-only (get-suspension (token-id uint))
  (map-get? suspensions { token-id: token-id })
)

(define-read-only (get-auditor-info (auditor principal))
  (map-get? auditors { auditor: auditor })
)

(define-read-only (is-batch-certified (token-id uint))
  (match (map-get? timber-batches { token-id: token-id })
    batch (is-eq (get status batch) STATUS-CERTIFIED)
    false
  )
)

(define-read-only (get-batch-status (token-id uint))
  (match (map-get? timber-batches { token-id: token-id })
    batch (ok (get status batch))
    ERR-TOKEN-NOT-FOUND
  )
)

(define-read-only (get-contract-info)
  (ok {
    owner:         CONTRACT-OWNER,
    last-token-id: (var-get last-token-id),
    base-uri:      (var-get base-uri),
    paused:        (var-get contract-paused)
  })
)

;; ============================================================
;; Admin Controls
;; ============================================================

(define-public (set-base-uri (new-uri (string-ascii 128)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (> (len new-uri) u0) ERR-INVALID-PARAMS)
    (var-set base-uri new-uri)
    (ok true)
  )
)

(define-public (set-token-uri-override (token-id uint) (uri (string-ascii 256)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (token-exists token-id) ERR-TOKEN-NOT-FOUND)
    (map-set token-uri-overrides { token-id: token-id } { uri: uri })
    (ok true)
  )
)

(define-public (pause-contract)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (var-set contract-paused true)
    (print { event: "contract-paused", paused-by: tx-sender, at-block: stacks-block-height })
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (var-set contract-paused false)
    (print { event: "contract-unpaused", unpaused-by: tx-sender, at-block: stacks-block-height })
    (ok true)
  )
)

;; ============================================================
;; Utility - uint-to-ascii (supports values 0-9999)
;; ============================================================
(define-private (uint-to-ascii (value uint))
  (if (<= value u9)
    (unwrap-panic (element-at "0123456789" value))
    (if (<= value u99)
      (concat
        (unwrap-panic (element-at "0123456789" (/ value u10)))
        (unwrap-panic (element-at "0123456789" (mod value u10))))
      (if (<= value u999)
        (concat
          (concat
            (unwrap-panic (element-at "0123456789" (/ value u100)))
            (unwrap-panic (element-at "0123456789" (/ (mod value u100) u10))))
          (unwrap-panic (element-at "0123456789" (mod value u10))))
        (concat
          (concat
            (concat
              (unwrap-panic (element-at "0123456789" (/ value u1000)))
              (unwrap-panic (element-at "0123456789" (/ (mod value u1000) u100))))
            (unwrap-panic (element-at "0123456789" (/ (mod value u100) u10))))
          (unwrap-panic (element-at "0123456789" (mod value u10)))))))
)
