CREATE TABLE IF NOT EXISTS payments (
                                        id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id             UUID NOT NULL UNIQUE,
    user_id              UUID NOT NULL,
    razorpay_order_id    VARCHAR(255) UNIQUE,
    razorpay_payment_id  VARCHAR(255),
    amount               BIGINT NOT NULL,
    currency             VARCHAR(3) NOT NULL DEFAULT 'INR',
    status               VARCHAR(50) NOT NULL DEFAULT 'PENDING',
    created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at           TIMESTAMPTZ
    );

CREATE INDEX IF NOT EXISTS idx_payments_order_id ON payments(order_id);
CREATE INDEX IF NOT EXISTS idx_payments_razorpay_order_id ON payments(razorpay_order_id);
CREATE INDEX IF NOT EXISTS idx_payments_status ON payments(status);