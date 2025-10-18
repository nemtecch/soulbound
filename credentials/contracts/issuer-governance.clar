;; Issuer Governance Contract for Soulbound Credentials
;; Implements DAO/Multisig approval process for managing authorized credential issuers

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant GOVERNANCE-THRESHOLD u2)
(define-constant PROPOSAL-DURATION u1000)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-EXISTS (err u202))
(define-constant ERR-INVALID-PROPOSAL (err u203))
(define-constant ERR-PROPOSAL-EXPIRED (err u204))
(define-constant ERR-ALREADY-APPROVED (err u205))
(define-constant ERR-THRESHOLD-NOT-MET (err u206))
(define-constant ERR-ALREADY-EXECUTED (err u208))

;; Data Variables
(define-data-var next-proposal-id uint u0)
(define-data-var governor-count uint u0)

;; Data Maps
;; Store authorized issuers and their credential types
(define-map issuer-registry
  {issuer: principal, cred-type: (string-ascii 50)}
  {authorized: bool, registration-date: uint, status: (string-ascii 20)}
)

;; Track governors
(define-map governors
  principal
  {is-active: bool, joined-date: uint}
)

;; Store governance proposals
(define-map proposals
  uint
  {
    proposer: principal,
    prop-type: (string-ascii 20),
    target-issuer: principal,
    cred-type: (string-ascii 50),
    description: (string-utf8 200),
    creation-block: uint,
    approval-count: uint,
    executed: bool,
    prop-status: (string-ascii 20)
  }
)

;; Track who approved each proposal
(define-map proposal-votes
  {proposal-id: uint, voter: principal}
  bool
)

;; Credential type authority mapping
(define-map credential-type-authority
  (string-ascii 50)
  {authority: principal, created-date: uint}
)

;; Public Functions

;; Check if caller is a governor
(define-private (is-governor-check (caller principal))
  (match (map-get? governors caller)
    gov (get is-active gov)
    false
  )
)

;; Check if proposal is still active
(define-private (is-proposal-active (creation-block uint))
  (< (- stacks-block-height creation-block) PROPOSAL-DURATION)
)

;; Add a new governor
(define-public (add-governor (new-governor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? governors new-governor)) ERR-ALREADY-EXISTS)
    
    (map-set governors new-governor {is-active: true, joined-date: stacks-block-height})
    (var-set governor-count (+ (var-get governor-count) u1))
    (ok true)
  )
)

;; Remove a governor
(define-public (remove-governor (governor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (match (map-get? governors governor)
      gov
      (begin
        (asserts! (get is-active gov) ERR-NOT-FOUND)
        (map-set governors governor {is-active: false, joined-date: (get joined-date gov)})
        (var-set governor-count (if (> (var-get governor-count) u0) (- (var-get governor-count) u1) u0))
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; Create proposal to add issuer
(define-public (propose-add-issuer 
  (issuer principal) 
  (credential-type (string-ascii 50)) 
  (description (string-utf8 200))
)
  (let ((proposal-id (var-get next-proposal-id)))
    (asserts! (is-governor-check tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq issuer tx-sender)) ERR-INVALID-PROPOSAL)
    
    (let ((registry-key {issuer: issuer, cred-type: credential-type}))
      (asserts! (is-none (map-get? issuer-registry registry-key)) ERR-ALREADY-EXISTS)
    )
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      prop-type: "add-issuer",
      target-issuer: issuer,
      cred-type: credential-type,
      description: description,
      creation-block: stacks-block-height,
      approval-count: u1,
      executed: false,
      prop-status: "pending"
    })
    
    (map-set proposal-votes {proposal-id: proposal-id, voter: tx-sender} true)
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Create proposal to remove issuer
(define-public (propose-remove-issuer 
  (issuer principal) 
  (credential-type (string-ascii 50)) 
  (reason (string-utf8 200))
)
  (let ((proposal-id (var-get next-proposal-id)))
    (asserts! (is-governor-check tx-sender) ERR-NOT-AUTHORIZED)
    
    (let ((registry-key {issuer: issuer, cred-type: credential-type}))
      (asserts! (is-some (map-get? issuer-registry registry-key)) ERR-NOT-FOUND)
    )
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      prop-type: "remove-issuer",
      target-issuer: issuer,
      cred-type: credential-type,
      description: reason,
      creation-block: stacks-block-height,
      approval-count: u1,
      executed: false,
      prop-status: "pending"
    })
    
    (map-set proposal-votes {proposal-id: proposal-id, voter: tx-sender} true)
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Approve a proposal
(define-public (approve-proposal (proposal-id uint))
  (begin
    (asserts! (is-governor-check tx-sender) ERR-NOT-AUTHORIZED)
    
    (match (map-get? proposals proposal-id)
      proposal
      (begin
        (asserts! (is-proposal-active (get creation-block proposal)) ERR-PROPOSAL-EXPIRED)
        (asserts! (is-eq (get prop-status proposal) "pending") ERR-INVALID-PROPOSAL)
        (asserts! (is-none (map-get? proposal-votes {proposal-id: proposal-id, voter: tx-sender})) ERR-ALREADY-APPROVED)
        
        (let ((new-approval-count (+ (get approval-count proposal) u1))
              (new-status (if (>= new-approval-count GOVERNANCE-THRESHOLD) "approved" "pending")))
          (map-set proposals proposal-id {
            proposer: (get proposer proposal),
            prop-type: (get prop-type proposal),
            target-issuer: (get target-issuer proposal),
            cred-type: (get cred-type proposal),
            description: (get description proposal),
            creation-block: (get creation-block proposal),
            approval-count: new-approval-count,
            executed: (get executed proposal),
            prop-status: new-status
          })
          
          (map-set proposal-votes {proposal-id: proposal-id, voter: tx-sender} true)
          (ok new-approval-count)
        )
      )
      ERR-NOT-FOUND
    )
  )
)

;; Execute an approved proposal
(define-public (execute-proposal (proposal-id uint))
  (begin
    (match (map-get? proposals proposal-id)
      proposal
      (begin
        (asserts! (>= (get approval-count proposal) GOVERNANCE-THRESHOLD) ERR-THRESHOLD-NOT-MET)
        (asserts! (not (get executed proposal)) ERR-ALREADY-EXECUTED)
        (asserts! (is-eq (get prop-status proposal) "approved") ERR-INVALID-PROPOSAL)
        
        (let ((prop-type (get prop-type proposal))
              (issuer (get target-issuer proposal))
              (cred-type (get cred-type proposal))
              (registry-key {issuer: issuer, cred-type: cred-type}))
          
          (if (is-eq prop-type "add-issuer")
            (map-set issuer-registry registry-key {
              authorized: true,
              registration-date: stacks-block-height,
              status: "active"
            })
            (if (is-eq prop-type "remove-issuer")
              (map-set issuer-registry registry-key {
                authorized: false,
                registration-date: stacks-block-height,
                status: "revoked"
              })
              false
            )
          )
          
          (map-set proposals proposal-id {
            proposer: (get proposer proposal),
            prop-type: (get prop-type proposal),
            target-issuer: (get target-issuer proposal),
            cred-type: (get cred-type proposal),
            description: (get description proposal),
            creation-block: (get creation-block proposal),
            approval-count: (get approval-count proposal),
            executed: true,
            prop-status: "executed"
          })
          
          (ok proposal-id)
        )
      )
      ERR-NOT-FOUND
    )
  )
)

;; Register a credential type with an authority
(define-public (register-credential-type 
  (credential-type (string-ascii 50)) 
  (authority principal)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set credential-type-authority credential-type {
      authority: authority,
      created-date: stacks-block-height
    })
    
    (ok true)
  )
)

;; Read-Only Functions

;; Check if an issuer is authorized for a credential type
(define-read-only (is-issuer-authorized (issuer principal) (credential-type (string-ascii 50)))
  (match (map-get? issuer-registry {issuer: issuer, cred-type: credential-type})
    reg (and (get authorized reg) (is-eq (get status reg) "active"))
    false
  )
)

;; Get issuer information
(define-read-only (get-issuer-info (issuer principal) (credential-type (string-ascii 50)))
  (map-get? issuer-registry {issuer: issuer, cred-type: credential-type})
)

;; Get proposal details
(define-read-only (get-proposal-info (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Check if a governor has approved a proposal
(define-read-only (has-governor-approved (proposal-id uint) (governor principal))
  (map-get? proposal-votes {proposal-id: proposal-id, voter: governor})
)

;; Get governor information
(define-read-only (get-governor-info (governor principal))
  (map-get? governors governor)
)

;; Get credential type authority
(define-read-only (get-credential-authority (credential-type (string-ascii 50)))
  (map-get? credential-type-authority credential-type)
)

;; Get governance state
(define-read-only (get-governance-state)
  {
    threshold: GOVERNANCE-THRESHOLD,
    proposal-duration: PROPOSAL-DURATION,
    total-governors: (var-get governor-count),
    next-proposal-id: (var-get next-proposal-id)
  }
)