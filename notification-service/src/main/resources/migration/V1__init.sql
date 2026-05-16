CREATE TABLE IF NOT EXISTS notifications (
                                             id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id   UUID NOT NULL,
    user_id    UUID NOT NULL,
    type       VARCHAR(100) NOT NULL,
    message    TEXT,
    status     VARCHAR(50) NOT NULL DEFAULT 'SENT',
    sent_at    TIMESTAMPTZ NOT NULL DEFAULT now()
    );

CREATE INDEX IF NOT EXISTS idx_notifications_order_id ON notifications(order_id);
CREATE INDEX IF NOT EXISTS idx_notifications_user_id ON notifications(user_id);