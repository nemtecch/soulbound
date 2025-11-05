;; Credential Revocation & Expiry System
;; Handles revocation by issuers and automatic expiry for time-bound credentials

(define-constant err-not-authorized (err u100))
(define-constant err-credential-not-found (err u101))
(define-constant err-already-revoked (err u102))
(define-constant err-credential-expired (err u103))

(define-map revoked-credentials
    uint
    {
        revoked-by: principal,
        revoked-at: uint,
        reason: (string-ascii 100)
    }
)

(define-map credential-expiry
    uint
    uint
)

(define-public (revoke-credential (credential-id uint) (issuer principal) (reason (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender issuer) err-not-authorized)
        (asserts! (is-none (map-get? revoked-credentials credential-id)) err-already-revoked)
        
        (map-set revoked-credentials credential-id {
            revoked-by: issuer,
            revoked-at: stacks-block-height,
            reason: reason
        })
        (ok true)
    )
)

(define-public (set-expiry (credential-id uint) (expiry-block uint))
    (begin
        (map-set credential-expiry credential-id expiry-block)
        (ok true)
    )
)

(define-read-only (is-revoked (credential-id uint))
    (is-some (map-get? revoked-credentials credential-id))
)

(define-read-only (is-expired (credential-id uint))
    (match (map-get? credential-expiry credential-id)
        expiry (>= stacks-block-height expiry)
        false
    )
)

(define-read-only (is-valid (credential-id uint))
    (ok (and 
        (not (is-revoked credential-id))
        (not (is-expired credential-id))
    ))
)

(define-read-only (get-revocation-details (credential-id uint))
    (map-get? revoked-credentials credential-id)
)

(define-read-only (get-expiry-date (credential-id uint))
    (map-get? credential-expiry credential-id)
)

(define-read-only (check-status (credential-id uint))
    (ok {
        is-revoked: (is-revoked credential-id),
        is-expired: (is-expired credential-id),
        is-valid: (and 
            (not (is-revoked credential-id))
            (not (is-expired credential-id))
        )
    })
)