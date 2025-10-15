;; Energy Marketplace Contract
;; Facilitates peer-to-peer energy trading with automated matching and settlements

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_INSUFFICIENT_BALANCE (err u402))
(define-constant ERR_ORDER_EXPIRED (err u403))
(define-constant ERR_ORDER_INACTIVE (err u405))
(define-constant ERR_SELF_TRADE (err u406))
(define-constant ERR_INVALID_PRICE (err u407))

;; Data Variables
(define-data-var next-order-id uint u1)
(define-data-var next-trade-id uint u1)
(define-data-var platform-fee-percentage uint u100) ;; 1% in basis points
(define-data-var total-volume-traded uint u0)
(define-data-var emergency-pause bool false)

;; Data Maps
(define-map energy-orders
    { order-id: uint }
    {
        seller: principal,
        energy-amount: uint,
        price-per-unit: uint,
        order-type: (string-ascii 8), ;; "buy" or "sell"
        expiry-block: uint,
        is-active: bool,
        location-zone: uint,
        renewable-certificate: uint,
        grid-section: uint
    }
)

(define-map energy-trades
    { trade-id: uint }
    {
        buy-order-id: uint,
        sell-order-id: uint,
        buyer: principal,
        seller: principal,
        energy-amount: uint,
        price-per-unit: uint,
        total-cost: uint,
        platform-fee: uint,
        trade-timestamp: uint,
        settlement-status: (string-ascii 16)
    }
)

(define-map user-balances
    { user: principal }
    {
        stx-balance: uint,
        energy-credits: uint,
        locked-funds: uint,
        reputation-score: uint
    }
)

(define-map market-metrics
    { date: uint, zone: uint }
    {
        total-volume: uint,
        average-price: uint,
        number-of-trades: uint,
        supply-demand-ratio: uint,
        grid-stability-impact: uint
    }
)

(define-map liquidity-pools
    { pool-id: uint }
    {
        zone: uint,
        total-liquidity: uint,
        provider-count: uint,
        average-price: uint,
        efficiency-score: uint
    }
)

;; Public Functions

;; Create a new energy sell order
(define-public (create-sell-order
    (energy-amount uint)
    (price-per-unit uint)
    (expiry-blocks uint)
    (location-zone uint)
    (renewable-certificate uint)
    (grid-section uint)
    )
    (let (
        (order-id (var-get next-order-id))
        (expiry-block (+ burn-block-height expiry-blocks))
    )
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        (asserts! (> energy-amount u0) ERR_INVALID_AMOUNT)
        (asserts! (> price-per-unit u0) ERR_INVALID_PRICE)
        (asserts! (> expiry-blocks u0) ERR_INVALID_AMOUNT)
        
        (map-set energy-orders
            { order-id: order-id }
            {
                seller: tx-sender,
                energy-amount: energy-amount,
                price-per-unit: price-per-unit,
                order-type: "sell",
                expiry-block: expiry-block,
                is-active: true,
                location-zone: location-zone,
                renewable-certificate: renewable-certificate,
                grid-section: grid-section
            }
        )
        
        (var-set next-order-id (+ order-id u1))
        (ok order-id)
    )
)

;; Create a new energy buy order
(define-public (create-buy-order
    (energy-amount uint)
    (price-per-unit uint)
    (expiry-blocks uint)
    (location-zone uint)
    (grid-section uint)
    )
    (let (
        (order-id (var-get next-order-id))
        (expiry-block (+ burn-block-height expiry-blocks))
        (total-cost (+ (* energy-amount price-per-unit) 
                      (/ (* (* energy-amount price-per-unit) (var-get platform-fee-percentage)) u10000)))
        (user-balance (default-to 
            { stx-balance: u0, energy-credits: u0, locked-funds: u0, reputation-score: u0 }
            (map-get? user-balances { user: tx-sender })))
    )
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        (asserts! (> energy-amount u0) ERR_INVALID_AMOUNT)
        (asserts! (> price-per-unit u0) ERR_INVALID_PRICE)
        (asserts! (>= (get stx-balance user-balance) total-cost) ERR_INSUFFICIENT_BALANCE)
        
        ;; Lock funds for the order
        (map-set user-balances
            { user: tx-sender }
            (merge user-balance {
                stx-balance: (- (get stx-balance user-balance) total-cost),
                locked-funds: (+ (get locked-funds user-balance) total-cost)
            })
        )
        
        (map-set energy-orders
            { order-id: order-id }
            {
                seller: tx-sender,
                energy-amount: energy-amount,
                price-per-unit: price-per-unit,
                order-type: "buy",
                expiry-block: expiry-block,
                is-active: true,
                location-zone: location-zone,
                renewable-certificate: u0,
                grid-section: grid-section
            }
        )
        
        (var-set next-order-id (+ order-id u1))
        (ok order-id)
    )
)

;; Execute a trade between buy and sell orders
(define-public (execute-trade
    (buy-order-id uint)
    (sell-order-id uint)
    (trade-amount uint)
    )
    (let (
        (buy-order (unwrap! (map-get? energy-orders { order-id: buy-order-id }) ERR_NOT_FOUND))
        (sell-order (unwrap! (map-get? energy-orders { order-id: sell-order-id }) ERR_NOT_FOUND))
        (trade-id (var-get next-trade-id))
        (current-block burn-block-height)
        (total-cost (* trade-amount (get price-per-unit sell-order)))
        (platform-fee (/ (* total-cost (var-get platform-fee-percentage)) u10000))
    )
        (asserts! (not (var-get emergency-pause)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get order-type buy-order) "buy") ERR_INVALID_AMOUNT)
        (asserts! (is-eq (get order-type sell-order) "sell") ERR_INVALID_AMOUNT)
        (asserts! (get is-active buy-order) ERR_ORDER_INACTIVE)
        (asserts! (get is-active sell-order) ERR_ORDER_INACTIVE)
        (asserts! (< current-block (get expiry-block buy-order)) ERR_ORDER_EXPIRED)
        (asserts! (< current-block (get expiry-block sell-order)) ERR_ORDER_EXPIRED)
        (asserts! (not (is-eq (get seller buy-order) (get seller sell-order))) ERR_SELF_TRADE)
        (asserts! (<= trade-amount (get energy-amount buy-order)) ERR_INVALID_AMOUNT)
        (asserts! (<= trade-amount (get energy-amount sell-order)) ERR_INVALID_AMOUNT)
        (asserts! (is-eq (get location-zone buy-order) (get location-zone sell-order)) ERR_INVALID_AMOUNT)
        
        ;; Execute the trade
        (unwrap! (process-payment (get seller buy-order) (get seller sell-order) total-cost platform-fee) ERR_INSUFFICIENT_BALANCE)
        
        ;; Record the trade
        (map-set energy-trades
            { trade-id: trade-id }
            {
                buy-order-id: buy-order-id,
                sell-order-id: sell-order-id,
                buyer: (get seller buy-order),
                seller: (get seller sell-order),
                energy-amount: trade-amount,
                price-per-unit: (get price-per-unit sell-order),
                total-cost: total-cost,
                platform-fee: platform-fee,
                trade-timestamp: current-block,
                settlement-status: "completed"
            }
        )
        
        ;; Update order quantities
        (map-set energy-orders
            { order-id: buy-order-id }
            (merge buy-order {
                energy-amount: (- (get energy-amount buy-order) trade-amount),
                is-active: (> (- (get energy-amount buy-order) trade-amount) u0)
            })
        )
        
        (map-set energy-orders
            { order-id: sell-order-id }
            (merge sell-order {
                energy-amount: (- (get energy-amount sell-order) trade-amount),
                is-active: (> (- (get energy-amount sell-order) trade-amount) u0)
            })
        )
        
        ;; Update global metrics
        (var-set total-volume-traded (+ (var-get total-volume-traded) trade-amount))
        (var-set next-trade-id (+ trade-id u1))
        
        ;; Update reputation scores
        (unwrap! (update-reputation (get seller buy-order) u5) ERR_UNAUTHORIZED)
        (unwrap! (update-reputation (get seller sell-order) u5) ERR_UNAUTHORIZED)
        
        (ok trade-id)
    )
)

;; Cancel an active order
(define-public (cancel-order (order-id uint))
    (let (
        (order-data (unwrap! (map-get? energy-orders { order-id: order-id }) ERR_NOT_FOUND))
        (user-balance (default-to 
            { stx-balance: u0, energy-credits: u0, locked-funds: u0, reputation-score: u0 }
            (map-get? user-balances { user: tx-sender })))
    )
        (asserts! (is-eq (get seller order-data) tx-sender) ERR_UNAUTHORIZED)
        (asserts! (get is-active order-data) ERR_ORDER_INACTIVE)
        
        ;; Deactivate order
        (map-set energy-orders
            { order-id: order-id }
            (merge order-data { is-active: false })
        )
        
        ;; Unlock funds if it's a buy order
        (if (is-eq (get order-type order-data) "buy")
            (let (
                (locked-amount (+ (* (get energy-amount order-data) (get price-per-unit order-data))
                                 (/ (* (* (get energy-amount order-data) (get price-per-unit order-data)) 
                                       (var-get platform-fee-percentage)) u10000)))
            )
                (map-set user-balances
                    { user: tx-sender }
                    (merge user-balance {
                        stx-balance: (+ (get stx-balance user-balance) locked-amount),
                        locked-funds: (- (get locked-funds user-balance) locked-amount)
                    })
                )
            )
            true ;; No funds to unlock for sell orders
        )
        
        (ok true)
    )
)

;; Deposit funds to user balance
(define-public (deposit-funds (amount uint))
    (let (
        (user-balance (default-to 
            { stx-balance: u0, energy-credits: u0, locked-funds: u0, reputation-score: u50 }
            (map-get? user-balances { user: tx-sender })))
    )
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        
        ;; Transfer STX to contract (simplified - in reality would use STX transfer)
        (map-set user-balances
            { user: tx-sender }
            (merge user-balance {
                stx-balance: (+ (get stx-balance user-balance) amount)
            })
        )
        
        (ok true)
    )
)

;; Update market metrics
(define-public (update-market-metrics
    (zone uint)
    (total-volume uint)
    (average-price uint)
    (number-of-trades uint)
    (supply-demand-ratio uint)
    (grid-stability-impact uint)
    )
    (let (
        (date burn-block-height)
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        
        (map-set market-metrics
            { date: date, zone: zone }
            {
                total-volume: total-volume,
                average-price: average-price,
                number-of-trades: number-of-trades,
                supply-demand-ratio: supply-demand-ratio,
                grid-stability-impact: grid-stability-impact
            }
        )
        
        (ok true)
    )
)

;; Emergency pause function
(define-public (toggle-emergency-pause)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set emergency-pause (not (var-get emergency-pause)))
        (ok (var-get emergency-pause))
    )
)

;; Private Functions

;; Process payment between buyer and seller
(define-private (process-payment 
    (buyer principal) 
    (seller principal) 
    (total-cost uint) 
    (platform-fee uint)
    )
    (let (
        (buyer-balance (default-to 
            { stx-balance: u0, energy-credits: u0, locked-funds: u0, reputation-score: u0 }
            (map-get? user-balances { user: buyer })))
        (seller-balance (default-to 
            { stx-balance: u0, energy-credits: u0, locked-funds: u0, reputation-score: u0 }
            (map-get? user-balances { user: seller })))
        (net-payment (- total-cost platform-fee))
    )
        ;; Update buyer balance (unlock funds)
        (map-set user-balances
            { user: buyer }
            (merge buyer-balance {
                locked-funds: (- (get locked-funds buyer-balance) total-cost)
            })
        )
        
        ;; Update seller balance (receive payment)
        (map-set user-balances
            { user: seller }
            (merge seller-balance {
                stx-balance: (+ (get stx-balance seller-balance) net-payment)
            })
        )
        
        (ok true)
    )
)

;; Update user reputation score
(define-private (update-reputation (user principal) (points uint))
    (let (
        (user-balance (default-to 
            { stx-balance: u0, energy-credits: u0, locked-funds: u0, reputation-score: u50 }
            (map-get? user-balances { user: user })))
    )
        (map-set user-balances
            { user: user }
            (merge user-balance {
                reputation-score: (+ (get reputation-score user-balance) points)
            })
        )
        (ok true)
    )
)

;; Read-only Functions

;; Get order details
(define-read-only (get-order (order-id uint))
    (map-get? energy-orders { order-id: order-id })
)

;; Get trade details
(define-read-only (get-trade (trade-id uint))
    (map-get? energy-trades { trade-id: trade-id })
)

;; Get user balance
(define-read-only (get-user-balance (user principal))
    (map-get? user-balances { user: user })
)

;; Get market metrics
(define-read-only (get-market-metrics (date uint) (zone uint))
    (map-get? market-metrics { date: date, zone: zone })
)

;; Get total volume traded
(define-read-only (get-total-volume)
    (var-get total-volume-traded)
)

;; Get current platform fee percentage
(define-read-only (get-platform-fee)
    (var-get platform-fee-percentage)
)

;; Check if trading is paused
(define-read-only (is-trading-paused)
    (var-get emergency-pause)
)

;; Calculate dynamic pricing based on supply and demand
(define-read-only (calculate-dynamic-price (base-price uint) (supply uint) (demand uint))
    (if (> demand supply)
        (+ base-price (/ (* base-price (- demand supply)) (* supply u10)))
        (if (> supply demand)
            (- base-price (/ (* base-price (- supply demand)) (* demand u10)))
            base-price
        )
    )
)

