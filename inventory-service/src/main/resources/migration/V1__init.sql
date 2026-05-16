migrationCREATE TABLE IF NOT EXISTS products (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name         VARCHAR(255) NOT NULL,
    description  TEXT,
    price        NUMERIC(10, 2) NOT NULL,
    stock_qty    INT NOT NULL DEFAULT 0,
    reserved_qty INT NOT NULL DEFAULT 0,
    version      BIGINT NOT NULL DEFAULT 0,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ,
    CONSTRAINT chk_stock_non_negative CHECK (stock_qty >= 0),
    CONSTRAINT chk_reserved_non_negative CHECK (reserved_qty >= 0)
);

CREATE INDEX IF NOT EXISTS idx_products_name ON products(name);