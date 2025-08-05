;; Internet Service Provider Coordination Contract
;; Manages multiple ISP access to public broadband networks

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-INPUT (err u201))
(define-constant ERR-ISP-NOT-FOUND (err u202))
(define-constant ERR-ALREADY-EXISTS (err u203))
(define-constant ERR-INSUFFICIENT-BANDWIDTH (err u204))

;; Data Variables
(define-data-var total-network-bandwidth uint u10000) ;; Total bandwidth in Mbps
(define-data-var allocated-bandwidth uint u0)
(define-data-var next-agreement-id uint u1)

;; Data Maps
(define-map isp-agreements
  { isp-address: principal }
  {
    agreement-id: uint,
    company-name: (string-ascii 100),
    allocated-bandwidth: uint,
    monthly-fee: uint,
    service-level: (string-ascii 20),
    start-date: uint,
    end-date: uint,
    status: (string-ascii 20),
    performance-score: uint
  }
)

(define-map bandwidth-allocations
  { zone-id: uint }
  {
    total-bandwidth: uint,
    allocated-bandwidth: uint,
    active-isps: uint,
    peak-usage: uint,
    average-usage: uint
  }
)

(define-map isp-performance-metrics
  { isp-address: principal, month: uint }
  {
    uptime-percentage: uint,
    average-speed: uint,
    customer-complaints: uint,
    service-quality-score: uint,
    revenue-generated: uint
  }
)

(define-map revenue-sharing
  { month: uint }
  {
    total-revenue: uint,
    infrastructure-maintenance: uint,
    community-programs: uint,
    distributed-to-isps: uint
  }
)

;; Read-only functions
(define-read-only (get-isp-agreement (isp-address principal))
  (map-get? isp-agreements { isp-address: isp-address })
)

(define-read-only (get-bandwidth-allocation (zone-id uint))
  (map-get? bandwidth-allocations { zone-id: zone-id })
)

(define-read-only (get-isp-performance (isp-address principal) (month uint))
  (map-get? isp-performance-metrics { isp-address: isp-address, month: month })
)

(define-read-only (get-revenue-sharing (month uint))
  (map-get? revenue-sharing { month: month })
)

(define-read-only (get-total-bandwidth)
  (var-get total-network-bandwidth)
)

(define-read-only (get-available-bandwidth)
  (- (var-get total-network-bandwidth) (var-get allocated-bandwidth))
)

(define-read-only (calculate-bandwidth-utilization)
  (if (> (var-get total-network-bandwidth) u0)
    (/ (* (var-get allocated-bandwidth) u100) (var-get total-network-bandwidth))
    u0
  )
)

;; Public functions
(define-public (register-isp-agreement
  (isp-address principal)
  (company-name (string-ascii 100))
  (requested-bandwidth uint)
  (monthly-fee uint)
  (service-level (string-ascii 20))
  (contract-duration uint)
)
  (let ((agreement-id (var-get next-agreement-id))
        (available-bw (get-available-bandwidth)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> requested-bandwidth u0) ERR-INVALID-INPUT)
    (asserts! (> monthly-fee u0) ERR-INVALID-INPUT)
    (asserts! (> contract-duration u0) ERR-INVALID-INPUT)
    (asserts! (<= requested-bandwidth available-bw) ERR-INSUFFICIENT-BANDWIDTH)
    (asserts! (is-none (get-isp-agreement isp-address)) ERR-ALREADY-EXISTS)

    (map-set isp-agreements
      { isp-address: isp-address }
      {
        agreement-id: agreement-id,
        company-name: company-name,
        allocated-bandwidth: requested-bandwidth,
        monthly-fee: monthly-fee,
        service-level: service-level,
        start-date: block-height,
        end-date: (+ block-height contract-duration),
        status: "active",
        performance-score: u100
      }
    )

    (var-set allocated-bandwidth (+ (var-get allocated-bandwidth) requested-bandwidth))
    (var-set next-agreement-id (+ agreement-id u1))

    (ok agreement-id)
  )
)

(define-public (update-bandwidth-allocation
  (isp-address principal)
  (new-bandwidth uint)
)
  (let ((agreement (unwrap! (get-isp-agreement isp-address) ERR-ISP-NOT-FOUND))
        (current-bw (get allocated-bandwidth agreement))
        (bandwidth-diff (if (> new-bandwidth current-bw)
                          (- new-bandwidth current-bw)
                          (- current-bw new-bandwidth))))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> new-bandwidth u0) ERR-INVALID-INPUT)

    ;; Check if we have enough bandwidth for increase
    (if (> new-bandwidth current-bw)
      (asserts! (<= bandwidth-diff (get-available-bandwidth)) ERR-INSUFFICIENT-BANDWIDTH)
      true
    )

    (map-set isp-agreements
      { isp-address: isp-address }
      (merge agreement { allocated-bandwidth: new-bandwidth })
    )

    ;; Update total allocated bandwidth
    (if (> new-bandwidth current-bw)
      (var-set allocated-bandwidth (+ (var-get allocated-bandwidth) bandwidth-diff))
      (var-set allocated-bandwidth (- (var-get allocated-bandwidth) bandwidth-diff))
    )

    (ok true)
  )
)

(define-public (record-isp-performance
  (isp-address principal)
  (month uint)
  (uptime-percentage uint)
  (average-speed uint)
  (customer-complaints uint)
  (revenue-generated uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (get-isp-agreement isp-address)) ERR-ISP-NOT-FOUND)
    (asserts! (<= uptime-percentage u100) ERR-INVALID-INPUT)
    (asserts! (> average-speed u0) ERR-INVALID-INPUT)

    (let ((quality-score (calculate-service-quality uptime-percentage customer-complaints)))
      (map-set isp-performance-metrics
        { isp-address: isp-address, month: month }
        {
          uptime-percentage: uptime-percentage,
          average-speed: average-speed,
          customer-complaints: customer-complaints,
          service-quality-score: quality-score,
          revenue-generated: revenue-generated
        }
      )

      ;; Update ISP agreement performance score
      (update-isp-performance-score isp-address quality-score)
    )

    (ok true)
  )
)

(define-public (allocate-zone-bandwidth
  (zone-id uint)
  (total-bandwidth uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> total-bandwidth u0) ERR-INVALID-INPUT)

    (map-set bandwidth-allocations
      { zone-id: zone-id }
      {
        total-bandwidth: total-bandwidth,
        allocated-bandwidth: u0,
        active-isps: u0,
        peak-usage: u0,
        average-usage: u0
      }
    )

    (ok true)
  )
)

(define-public (distribute-monthly-revenue
  (month uint)
  (total-revenue uint)
  (maintenance-percentage uint)
  (community-percentage uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> total-revenue u0) ERR-INVALID-INPUT)
    (asserts! (<= (+ maintenance-percentage community-percentage) u100) ERR-INVALID-INPUT)

    (let ((maintenance-amount (/ (* total-revenue maintenance-percentage) u100))
          (community-amount (/ (* total-revenue community-percentage) u100))
          (isp-amount (- total-revenue (+ maintenance-amount community-amount))))

      (map-set revenue-sharing
        { month: month }
        {
          total-revenue: total-revenue,
          infrastructure-maintenance: maintenance-amount,
          community-programs: community-amount,
          distributed-to-isps: isp-amount
        }
      )
    )

    (ok true)
  )
)

(define-public (terminate-isp-agreement (isp-address principal))
  (let ((agreement (unwrap! (get-isp-agreement isp-address) ERR-ISP-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (map-set isp-agreements
      { isp-address: isp-address }
      (merge agreement { status: "terminated" })
    )

    ;; Free up the bandwidth
    (var-set allocated-bandwidth
      (- (var-get allocated-bandwidth) (get allocated-bandwidth agreement)))

    (ok true)
  )
)

;; Private functions
(define-private (calculate-service-quality (uptime uint) (complaints uint))
  (let ((uptime-score (if (>= uptime u99) u50 (/ (* uptime u50) u100)))
        (complaint-penalty (if (> complaints u10) u20 (/ (* complaints u2) u1))))
    (if (> (+ uptime-score u50) complaint-penalty)
      (- (+ uptime-score u50) complaint-penalty)
      u0
    )
  )
)

(define-private (update-isp-performance-score (isp-address principal) (new-score uint))
  (let ((agreement (unwrap-panic (get-isp-agreement isp-address))))
    (map-set isp-agreements
      { isp-address: isp-address }
      (merge agreement { performance-score: new-score })
    )
  )
)
