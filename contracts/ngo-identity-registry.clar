;; NGO Partnership Identity System
;; A decentralized identity verification platform for non-governmental organizations
;; Prevents fraud through blockchain-backed verification and reputation tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-self-partnership (err u105))
(define-constant err-partnership-exists (err u106))
(define-constant err-invalid-verification (err u107))
(define-constant err-reputation-too-low (err u108))
(define-constant err-max-partnerships (err u109))
(define-constant err-not-partner (err u110))
(define-constant err-already-endorsed (err u111))
(define-constant err-invalid-dispute (err u112))

;; Configuration Constants
(define-constant max-partnerships-per-org u100)
(define-constant min-reputation-for-partnerships u10)
(define-constant endorsement-reputation-boost u5)
(define-constant partnership-completion-boost u10)
(define-constant dispute-reputation-penalty u15)

;; Data Variables
(define-data-var organization-counter uint u0)
(define-data-var partnership-counter uint u0)
(define-data-var platform-admin principal contract-owner)

;; Verification Tier Levels
(define-constant verification-tier-unverified u0)
(define-constant verification-tier-basic u1)
(define-constant verification-tier-standard u2)
(define-constant verification-tier-premium u3)

;; Partnership Status
(define-constant status-pending u0)
(define-constant status-active u1)
(define-constant status-completed u2)
(define-constant status-disputed u3)
(define-constant status-cancelled u4)

;; Organization Data Structure
(define-map organizations
  { org-id: uint }
  {
    principal-owner: principal,
    name: (string-ascii 100),
    mission: (string-utf8 500),
    sector: (string-ascii 50),
    operational-region: (string-ascii 100),
    registration-block: uint,
    verification-tier: uint,
    is-active: bool,
    website: (string-ascii 200),
    contact-email: (string-ascii 100)
  }
)

;; Principal to Organization ID mapping
(define-map principal-to-org-id
  { principal-owner: principal }
  { org-id: uint }
)

;; Reputation Data
(define-map organization-reputation
  { org-id: uint }
  {
    reputation-score: uint,
    total-partnerships: uint,
    completed-partnerships: uint,
    active-partnerships: uint,
    endorsements-received: uint,
    disputes-filed: uint,
    disputes-against: uint,
    last-activity-block: uint
  }
)

;; Partnership Data Structure
(define-map partnerships
  { partnership-id: uint }
  {
    org-one-id: uint,
    org-two-id: uint,
    partnership-name: (string-utf8 200),
    description: (string-utf8 500),
    start-block: uint,
    end-block: (optional uint),
    status: uint,
    proposed-by: uint,
    accepted-by: (optional uint),
    partnership-type: (string-ascii 50)
  }
)

;; Partnership Endorsements
(define-map partnership-endorsements
  { partnership-id: uint, endorser-org-id: uint }
  { endorsed-at-block: uint, endorsement-note: (string-utf8 200) }
)

;; Dispute Records
(define-map disputes
  { partnership-id: uint, disputing-org-id: uint }
  {
    dispute-reason: (string-utf8 500),
    filed-at-block: uint,
    resolved: bool,
    resolution-note: (optional (string-utf8 500))
  }
)

;; Verification Requests
(define-map verification-requests
  { org-id: uint }
  {
    requested-tier: uint,
    request-block: uint,
    supporting-docs: (string-utf8 500),
    status: (string-ascii 20)
  }
)

;; Read-only functions

(define-read-only (get-organization (org-id uint))
  (map-get? organizations { org-id: org-id })
)

(define-read-only (get-org-id-by-principal (principal-owner principal))
  (map-get? principal-to-org-id { principal-owner: principal-owner })
)

(define-read-only (get-organization-reputation (org-id uint))
  (map-get? organization-reputation { org-id: org-id })
)

(define-read-only (get-partnership (partnership-id uint))
  (map-get? partnerships { partnership-id: partnership-id })
)

(define-read-only (get-partnership-endorsement (partnership-id uint) (endorser-org-id uint))
  (map-get? partnership-endorsements 
    { partnership-id: partnership-id, endorser-org-id: endorser-org-id }
  )
)

(define-read-only (get-dispute (partnership-id uint) (disputing-org-id uint))
  (map-get? disputes 
    { partnership-id: partnership-id, disputing-org-id: disputing-org-id }
  )
)

(define-read-only (get-verification-request (org-id uint))
  (map-get? verification-requests { org-id: org-id })
)

(define-read-only (get-organization-counter)
  (ok (var-get organization-counter))
)

(define-read-only (get-partnership-counter)
  (ok (var-get partnership-counter))
)

(define-read-only (is-organization-verified (org-id uint))
  (match (get-organization org-id)
    org-data (ok (>= (get verification-tier org-data) verification-tier-basic))
    (err err-not-found)
  )
)

(define-read-only (calculate-trust-score (org-id uint))
  (match (get-organization-reputation org-id)
    reputation-data
      (let
        (
          (base-score (get reputation-score reputation-data))
          (completion-rate 
            (if (> (get total-partnerships reputation-data) u0)
              (/ (* (get completed-partnerships reputation-data) u100) 
                 (get total-partnerships reputation-data))
              u0
            )
          )
          (dispute-penalty (* (get disputes-against reputation-data) u10))
          (endorsement-bonus (* (get endorsements-received reputation-data) u3))
        )
        (ok (+ (+ base-score endorsement-bonus) (- completion-rate dispute-penalty)))
      )
    (err err-not-found)
  )
)

;; Public functions

(define-public (register-organization 
  (name (string-ascii 100))
  (mission (string-utf8 500))
  (sector (string-ascii 50))
  (operational-region (string-ascii 100))
  (website (string-ascii 200))
  (contact-email (string-ascii 100))
)
  (let
    (
      (new-org-id (+ (var-get organization-counter) u1))
    )
    ;; Check if principal already has an organization
    (asserts! (is-none (get-org-id-by-principal tx-sender)) (err err-already-exists))
    
    ;; Create organization record
    (map-set organizations
      { org-id: new-org-id }
      {
        principal-owner: tx-sender,
        name: name,
        mission: mission,
        sector: sector,
        operational-region: operational-region,
        registration-block: stacks-block-height,
        verification-tier: verification-tier-unverified,
        is-active: true,
        website: website,
        contact-email: contact-email
      }
    )
    
    ;; Map principal to org ID
    (map-set principal-to-org-id
      { principal-owner: tx-sender }
      { org-id: new-org-id }
    )
    
    ;; Initialize reputation
    (map-set organization-reputation
      { org-id: new-org-id }
      {
        reputation-score: u50,
        total-partnerships: u0,
        completed-partnerships: u0,
        active-partnerships: u0,
        endorsements-received: u0,
        disputes-filed: u0,
        disputes-against: u0,
        last-activity-block: stacks-block-height
      }
    )
    
    ;; Increment counter
    (var-set organization-counter new-org-id)
    (ok new-org-id)
  )
)

(define-public (update-organization-info
  (org-id uint)
  (mission (string-utf8 500))
  (website (string-ascii 200))
  (contact-email (string-ascii 100))
)
  (let
    (
      (org-data (unwrap! (get-organization org-id) (err err-not-found)))
    )
    ;; Verify ownership
    (asserts! (is-eq tx-sender (get principal-owner org-data)) (err err-unauthorized))
    
    ;; Update organization
    (map-set organizations
      { org-id: org-id }
      (merge org-data {
        mission: mission,
        website: website,
        contact-email: contact-email
      })
    )
    (ok true)
  )
)

(define-public (propose-partnership
  (partner-org-id uint)
  (partnership-name (string-utf8 200))
  (description (string-utf8 500))
  (partnership-type (string-ascii 50))
)
  (let
    (
      (proposer-org-id-data (unwrap! (get-org-id-by-principal tx-sender) (err err-not-found)))
      (proposer-org-id (get org-id proposer-org-id-data))
      (proposer-org (unwrap! (get-organization proposer-org-id) (err err-not-found)))
      (partner-org (unwrap! (get-organization partner-org-id) (err err-not-found)))
      (proposer-reputation (unwrap! (get-organization-reputation proposer-org-id) (err err-not-found)))
      (new-partnership-id (+ (var-get partnership-counter) u1))
    )
    ;; Validate
    (asserts! (not (is-eq proposer-org-id partner-org-id)) (err err-self-partnership))
    (asserts! (get is-active proposer-org) (err err-invalid-status))
    (asserts! (get is-active partner-org) (err err-invalid-status))
    (asserts! 
      (>= (get reputation-score proposer-reputation) min-reputation-for-partnerships) 
      (err err-reputation-too-low)
    )
    (asserts! 
      (< (get total-partnerships proposer-reputation) max-partnerships-per-org) 
      (err err-max-partnerships)
    )
    
    ;; Create partnership
    (map-set partnerships
      { partnership-id: new-partnership-id }
      {
        org-one-id: proposer-org-id,
        org-two-id: partner-org-id,
        partnership-name: partnership-name,
        description: description,
        start-block: stacks-block-height,
        end-block: none,
        status: status-pending,
        proposed-by: proposer-org-id,
        accepted-by: none,
        partnership-type: partnership-type
      }
    )
    
    ;; Increment counter
    (var-set partnership-counter new-partnership-id)
    (ok new-partnership-id)
  )
)

(define-public (accept-partnership (partnership-id uint))
  (let
    (
      (partnership-data (unwrap! (get-partnership partnership-id) (err err-not-found)))
      (acceptor-org-id-data (unwrap! (get-org-id-by-principal tx-sender) (err err-not-found)))
      (acceptor-org-id (get org-id acceptor-org-id-data))
      (acceptor-reputation (unwrap! (get-organization-reputation acceptor-org-id) (err err-not-found)))
      (proposer-reputation (unwrap! (get-organization-reputation (get org-one-id partnership-data)) (err err-not-found)))
    )
    ;; Validate
    (asserts! (is-eq acceptor-org-id (get org-two-id partnership-data)) (err err-unauthorized))
    (asserts! (is-eq (get status partnership-data) status-pending) (err err-invalid-status))
    
    ;; Update partnership status
    (map-set partnerships
      { partnership-id: partnership-id }
      (merge partnership-data {
        status: status-active,
        accepted-by: (some acceptor-org-id)
      })
    )
    
    ;; Update reputation for both organizations
    (map-set organization-reputation
      { org-id: acceptor-org-id }
      (merge acceptor-reputation {
        total-partnerships: (+ (get total-partnerships acceptor-reputation) u1),
        active-partnerships: (+ (get active-partnerships acceptor-reputation) u1),
        last-activity-block: stacks-block-height
      })
    )
    
    (map-set organization-reputation
      { org-id: (get org-one-id partnership-data) }
      (merge proposer-reputation {
        total-partnerships: (+ (get total-partnerships proposer-reputation) u1),
        active-partnerships: (+ (get active-partnerships proposer-reputation) u1),
        last-activity-block: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (complete-partnership (partnership-id uint))
  (let
    (
      (partnership-data (unwrap! (get-partnership partnership-id) (err err-not-found)))
      (caller-org-id-data (unwrap! (get-org-id-by-principal tx-sender) (err err-not-found)))
      (caller-org-id (get org-id caller-org-id-data))
      (org-one-reputation (unwrap! (get-organization-reputation (get org-one-id partnership-data)) (err err-not-found)))
      (org-two-reputation (unwrap! (get-organization-reputation (get org-two-id partnership-data)) (err err-not-found)))
    )
    ;; Validate
    (asserts! 
      (or 
        (is-eq caller-org-id (get org-one-id partnership-data))
        (is-eq caller-org-id (get org-two-id partnership-data))
      )
      (err err-unauthorized)
    )
    (asserts! (is-eq (get status partnership-data) status-active) (err err-invalid-status))
    
    ;; Update partnership
    (map-set partnerships
      { partnership-id: partnership-id }
      (merge partnership-data {
        status: status-completed,
        end-block: (some stacks-block-height)
      })
    )
    
    ;; Update reputation for org-one
    (map-set organization-reputation
      { org-id: (get org-one-id partnership-data) }
      (merge org-one-reputation {
        reputation-score: (+ (get reputation-score org-one-reputation) partnership-completion-boost),
        completed-partnerships: (+ (get completed-partnerships org-one-reputation) u1),
        active-partnerships: (- (get active-partnerships org-one-reputation) u1),
        last-activity-block: stacks-block-height
      })
    )
    
    ;; Update reputation for org-two
    (map-set organization-reputation
      { org-id: (get org-two-id partnership-data) }
      (merge org-two-reputation {
        reputation-score: (+ (get reputation-score org-two-reputation) partnership-completion-boost),
        completed-partnerships: (+ (get completed-partnerships org-two-reputation) u1),
        active-partnerships: (- (get active-partnerships org-two-reputation) u1),
        last-activity-block: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (endorse-partnership (partnership-id uint))
  (let
    (
      (partnership-data (unwrap! (get-partnership partnership-id) (err err-not-found)))
      (endorser-org-id-data (unwrap! (get-org-id-by-principal tx-sender) (err err-not-found)))
      (endorser-org-id (get org-id endorser-org-id-data))
      (org-one-reputation (unwrap! (get-organization-reputation (get org-one-id partnership-data)) (err err-not-found)))
      (org-two-reputation (unwrap! (get-organization-reputation (get org-two-id partnership-data)) (err err-not-found)))
    )
    ;; Validate
    (asserts! 
      (not 
        (or 
          (is-eq endorser-org-id (get org-one-id partnership-data))
          (is-eq endorser-org-id (get org-two-id partnership-data))
        )
      )
      (err err-unauthorized)
    )
    (asserts! 
      (is-none (get-partnership-endorsement partnership-id endorser-org-id)) 
      (err err-already-endorsed)
    )
    (asserts! (is-eq (get status partnership-data) status-completed) (err err-invalid-status))
    
    ;; Record endorsement
    (map-set partnership-endorsements
      { partnership-id: partnership-id, endorser-org-id: endorser-org-id }
      {
        endorsed-at-block: stacks-block-height,
        endorsement-note: u"Third-party endorsement"
      }
    )
    
    ;; Boost reputation for both partners
    (map-set organization-reputation
      { org-id: (get org-one-id partnership-data) }
      (merge org-one-reputation {
        reputation-score: (+ (get reputation-score org-one-reputation) endorsement-reputation-boost),
        endorsements-received: (+ (get endorsements-received org-one-reputation) u1)
      })
    )
    
    (map-set organization-reputation
      { org-id: (get org-two-id partnership-data) }
      (merge org-two-reputation {
        reputation-score: (+ (get reputation-score org-two-reputation) endorsement-reputation-boost),
        endorsements-received: (+ (get endorsements-received org-two-reputation) u1)
      })
    )
    
    (ok true)
  )
)

(define-public (file-dispute 
  (partnership-id uint) 
  (dispute-reason (string-utf8 500))
)
  (let
    (
      (partnership-data (unwrap! (get-partnership partnership-id) (err err-not-found)))
      (disputer-org-id-data (unwrap! (get-org-id-by-principal tx-sender) (err err-not-found)))
      (disputer-org-id (get org-id disputer-org-id-data))
      (disputer-reputation (unwrap! (get-organization-reputation disputer-org-id) (err err-not-found)))
      (other-org-id 
        (if (is-eq disputer-org-id (get org-one-id partnership-data))
          (get org-two-id partnership-data)
          (get org-one-id partnership-data)
        )
      )
      (other-org-reputation (unwrap! (get-organization-reputation other-org-id) (err err-not-found)))
    )
    ;; Validate
    (asserts! 
      (or 
        (is-eq disputer-org-id (get org-one-id partnership-data))
        (is-eq disputer-org-id (get org-two-id partnership-data))
      )
      (err err-not-partner)
    )
    (asserts! 
      (is-none (get-dispute partnership-id disputer-org-id)) 
      (err err-invalid-dispute)
    )
    
    ;; Record dispute
    (map-set disputes
      { partnership-id: partnership-id, disputing-org-id: disputer-org-id }
      {
        dispute-reason: dispute-reason,
        filed-at-block: stacks-block-height,
        resolved: false,
        resolution-note: none
      }
    )
    
    ;; Update partnership status
    (map-set partnerships
      { partnership-id: partnership-id }
      (merge partnership-data { status: status-disputed })
    )
    
    ;; Update reputation
    (map-set organization-reputation
      { org-id: disputer-org-id }
      (merge disputer-reputation {
        disputes-filed: (+ (get disputes-filed disputer-reputation) u1),
        last-activity-block: stacks-block-height
      })
    )
    
    (map-set organization-reputation
      { org-id: other-org-id }
      (merge other-org-reputation {
        disputes-against: (+ (get disputes-against other-org-reputation) u1),
        reputation-score: 
          (if (>= (get reputation-score other-org-reputation) dispute-reputation-penalty)
            (- (get reputation-score other-org-reputation) dispute-reputation-penalty)
            u0
          )
      })
    )
    
    (ok true)
  )
)

(define-public (request-verification
  (requested-tier uint)
  (supporting-docs (string-utf8 500))
)
  (let
    (
      (org-id-data (unwrap! (get-org-id-by-principal tx-sender) (err err-not-found)))
      (org-id (get org-id org-id-data))
      (org-data (unwrap! (get-organization org-id) (err err-not-found)))
    )
    ;; Validate
    (asserts! (get is-active org-data) (err err-invalid-status))
    (asserts! (<= requested-tier verification-tier-premium) (err err-invalid-verification))
    (asserts! (> requested-tier (get verification-tier org-data)) (err err-invalid-verification))
    
    ;; Create verification request
    (map-set verification-requests
      { org-id: org-id }
      {
        requested-tier: requested-tier,
        request-block: stacks-block-height,
        supporting-docs: supporting-docs,
        status: "pending"
      }
    )
    
    (ok true)
  )
)

;; Admin functions

(define-public (approve-verification (org-id uint) (approved-tier uint))
  (let
    (
      (org-data (unwrap! (get-organization org-id) (err err-not-found)))
      (verification-request (unwrap! (get-verification-request org-id) (err err-not-found)))
    )
    ;; Only admin can approve
    (asserts! (is-eq tx-sender (var-get platform-admin)) (err err-owner-only))
    (asserts! (<= approved-tier verification-tier-premium) (err err-invalid-verification))
    
    ;; Update organization verification tier
    (map-set organizations
      { org-id: org-id }
      (merge org-data { verification-tier: approved-tier })
    )
    
    ;; Update request status
    (map-set verification-requests
      { org-id: org-id }
      (merge verification-request { status: "approved" })
    )
    
    (ok true)
  )
)

(define-public (set-platform-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get platform-admin)) (err err-owner-only))
    (var-set platform-admin new-admin)
    (ok true)
  )
)

;; title: ngo-identity-registry
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

