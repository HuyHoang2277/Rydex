-- ============================================================================
-- V1: Core 3NF Multi-Brand New Car Dealership Schema (Branch-Ready from Day 1)
-- Target: PostgreSQL 18
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- ----------------------------------------------------------------------------
-- 1. branches: Showroom / Chi nhanh (Single-Store -> Multi-Branch ready)
-- ----------------------------------------------------------------------------
CREATE TABLE branches (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code            VARCHAR(32)  NOT NULL UNIQUE,
    name            VARCHAR(160) NOT NULL,
    city_code       VARCHAR(32)  NOT NULL,
    city_name       VARCHAR(100) NOT NULL,
    address         VARCHAR(300) NOT NULL,
    phone           VARCHAR(32)  NOT NULL,
    email           VARCHAR(120),
    opening_hours   VARCHAR(120) NOT NULL DEFAULT '08:00 - 20:00 (Thứ 2 - Chủ Nhật)',
    latitude        NUMERIC(10, 7),
    longitude       NUMERIC(10, 7),
    is_headquarters BOOLEAN      NOT NULL DEFAULT FALSE,
    active          BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX uq_branches_single_active_hq
    ON branches (is_headquarters)
    WHERE is_headquarters = TRUE AND active = TRUE;

-- ----------------------------------------------------------------------------
-- 2. brands: Hang xe
-- ----------------------------------------------------------------------------
CREATE TABLE brands (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name        VARCHAR(100) NOT NULL UNIQUE,
    slug        VARCHAR(100) NOT NULL UNIQUE,
    country     VARCHAR(80)  NOT NULL,
    logo_url    VARCHAR(500),
    description TEXT,
    sort_order  INT          NOT NULL DEFAULT 0,
    active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_brands_name_trgm ON brands USING GIN (name gin_trgm_ops);

-- ----------------------------------------------------------------------------
-- 3. car_models: Dong xe (Camry, CX-5, CR-V, VF 8...)
-- ----------------------------------------------------------------------------
CREATE TABLE car_models (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    brand_id    UUID         NOT NULL REFERENCES brands (id) ON DELETE RESTRICT,
    name        VARCHAR(120) NOT NULL,
    slug        VARCHAR(140) NOT NULL UNIQUE,
    body_type   VARCHAR(32)  NOT NULL,
    segment     VARCHAR(32)  NOT NULL,
    seat_count  INT          NOT NULL DEFAULT 5,
    summary     TEXT,
    active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_car_models_brand_name UNIQUE (brand_id, name),
    CONSTRAINT chk_car_models_body_type CHECK (
        body_type IN ('SEDAN', 'SUV', 'CROSSOVER', 'MPV', 'HATCHBACK', 'COUPE', 'PICKUP')
    ),
    CONSTRAINT chk_car_models_segment CHECK (
        segment IN ('A', 'B', 'C', 'D', 'E', 'LUXURY', 'PERFORMANCE')
    ),
    CONSTRAINT chk_car_models_seat_count CHECK (seat_count BETWEEN 2 AND 16)
);

CREATE INDEX idx_car_models_brand_id  ON car_models (brand_id);
CREATE INDEX idx_car_models_body_type ON car_models (body_type);
CREATE INDEX idx_car_models_name_trgm ON car_models USING GIN (name gin_trgm_ops);

-- ----------------------------------------------------------------------------
-- 4. car_variants: Phien ban / Trim (Catalog SKU)
-- ----------------------------------------------------------------------------
CREATE TABLE car_variants (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    model_id            UUID         NOT NULL REFERENCES car_models (id) ON DELETE RESTRICT,
    name                VARCHAR(160) NOT NULL,
    slug                VARCHAR(180) NOT NULL UNIQUE,
    model_year          INT          NOT NULL,
    origin              VARCHAR(16)  NOT NULL DEFAULT 'CKD',
    powertrain_type     VARCHAR(24)  NOT NULL,
    transmission        VARCHAR(80)  NOT NULL,
    drivetrain          VARCHAR(16)  NOT NULL,
    base_price_vnd      BIGINT       NOT NULL,
    deposit_amount_vnd  BIGINT       NOT NULL DEFAULT 20000000,
    specifications      JSONB        NOT NULL DEFAULT '{}'::jsonb,
    highlights          JSONB        NOT NULL DEFAULT '[]'::jsonb,
    featured            BOOLEAN      NOT NULL DEFAULT FALSE,
    active              BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at          TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_car_variants_model_name_year UNIQUE (model_id, name, model_year),
    CONSTRAINT chk_car_variants_year CHECK (model_year BETWEEN 2020 AND 2035),
    CONSTRAINT chk_car_variants_origin CHECK (origin IN ('CKD', 'CBU')),
    CONSTRAINT chk_car_variants_powertrain CHECK (powertrain_type IN ('ICE', 'HYBRID', 'PHEV', 'BEV')),
    CONSTRAINT chk_car_variants_drivetrain CHECK (drivetrain IN ('FWD', 'RWD', 'AWD', '4WD')),
    CONSTRAINT chk_car_variants_price CHECK (base_price_vnd > 0),
    CONSTRAINT chk_car_variants_deposit CHECK (deposit_amount_vnd > 0 AND deposit_amount_vnd < base_price_vnd)
);

CREATE INDEX idx_car_variants_model_id   ON car_variants (model_id);
CREATE INDEX idx_car_variants_price      ON car_variants (base_price_vnd);
CREATE INDEX idx_car_variants_powertrain ON car_variants (powertrain_type);
CREATE INDEX idx_car_variants_specs_gin  ON car_variants USING GIN (specifications);
CREATE INDEX idx_car_variants_name_trgm  ON car_variants USING GIN (name gin_trgm_ops);

-- ----------------------------------------------------------------------------
-- 5. variant_colors: Tuy chon mau son ngoai that (chuan 3NF)
-- ----------------------------------------------------------------------------
CREATE TABLE variant_colors (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    variant_id    UUID        NOT NULL REFERENCES car_variants (id) ON DELETE CASCADE,
    color_code    VARCHAR(40) NOT NULL,
    color_name    VARCHAR(80) NOT NULL,
    hex_color     VARCHAR(16) NOT NULL,
    paint_finish  VARCHAR(24) NOT NULL DEFAULT 'METALLIC',
    surcharge_vnd BIGINT      NOT NULL DEFAULT 0,
    is_default    BOOLEAN     NOT NULL DEFAULT FALSE,
    sort_order    INT         NOT NULL DEFAULT 0,

    CONSTRAINT uq_variant_colors_code UNIQUE (variant_id, color_code),
    CONSTRAINT chk_variant_colors_finish CHECK (paint_finish IN ('SOLID', 'METALLIC', 'PEARL', 'MATTE')),
    CONSTRAINT chk_variant_colors_surcharge CHECK (surcharge_vnd >= 0)
);

CREATE INDEX idx_variant_colors_variant_id ON variant_colors (variant_id);
CREATE UNIQUE INDEX uq_variant_colors_single_default
    ON variant_colors (variant_id)
    WHERE is_default = TRUE;

-- ----------------------------------------------------------------------------
-- 6. variant_media: Anh studio theo mau, gallery ngoai/noi that, brochure
-- ----------------------------------------------------------------------------
CREATE TABLE variant_media (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    variant_id  UUID         NOT NULL REFERENCES car_variants (id) ON DELETE CASCADE,
    color_id    UUID                  REFERENCES variant_colors (id) ON DELETE SET NULL,
    media_type  VARCHAR(24)  NOT NULL,
    asset_url   VARCHAR(600) NOT NULL,
    alt_text    VARCHAR(200),
    is_primary  BOOLEAN      NOT NULL DEFAULT FALSE,
    sort_order  INT          NOT NULL DEFAULT 0,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

    CONSTRAINT chk_variant_media_type CHECK (
        media_type IN ('COLOR_HERO', 'EXTERIOR', 'INTERIOR', 'BROCHURE_PDF')
    ),
    CONSTRAINT chk_variant_media_color_hero_requires_color CHECK (
        media_type <> 'COLOR_HERO' OR color_id IS NOT NULL
    )
);

CREATE INDEX idx_variant_media_variant_id ON variant_media (variant_id);
CREATE INDEX idx_variant_media_color_id   ON variant_media (color_id);
CREATE UNIQUE INDEX uq_variant_media_single_color_hero
    ON variant_media (variant_id, color_id)
    WHERE media_type = 'COLOR_HERO';

-- ----------------------------------------------------------------------------
-- 7. vehicle_units: Kho xe vat ly theo so khung VIN (Optimistic Locking)
-- ----------------------------------------------------------------------------
CREATE TABLE vehicle_units (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    variant_id       UUID        NOT NULL REFERENCES car_variants (id)   ON DELETE RESTRICT,
    branch_id        UUID        NOT NULL REFERENCES branches (id)       ON DELETE RESTRICT,
    color_id         UUID        NOT NULL REFERENCES variant_colors (id) ON DELETE RESTRICT,
    vin              VARCHAR(32) NOT NULL UNIQUE,
    engine_number    VARCHAR(64) NOT NULL UNIQUE,
    interior_color   VARCHAR(80) NOT NULL DEFAULT 'Đen Da Cao Cấp',
    manufacture_year INT         NOT NULL,
    unit_purpose     VARCHAR(24) NOT NULL DEFAULT 'FOR_SALE',
    status           VARCHAR(32) NOT NULL DEFAULT 'IN_STOCK',
    import_cost_vnd  BIGINT,
    arrival_date     DATE        NOT NULL DEFAULT CURRENT_DATE,
    version          BIGINT      NOT NULL DEFAULT 0,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT chk_vehicle_units_year CHECK (manufacture_year BETWEEN 2020 AND 2035),
    CONSTRAINT chk_vehicle_units_purpose CHECK (unit_purpose IN ('FOR_SALE', 'DEMO_TEST_DRIVE')),
    CONSTRAINT chk_vehicle_units_status CHECK (
        status IN (
            'IN_STOCK',
            'HOLD_PENDING_PAYMENT',
            'RESERVED_FOR_CUSTOMER',
            'CONTRACT_SIGNED',
            'DELIVERED',
            'IN_TRANSIT',
            'MAINTENANCE'
        )
    ),
    CONSTRAINT chk_vehicle_units_import_cost CHECK (import_cost_vnd IS NULL OR import_cost_vnd > 0)
);

CREATE INDEX idx_vehicle_units_stock_lookup
    ON vehicle_units (variant_id, branch_id, color_id, unit_purpose, status);

-- ----------------------------------------------------------------------------
-- 8. tax_fee_policies: Bieu thue & phi lan banh dong theo tinh thanh
-- ----------------------------------------------------------------------------
CREATE TABLE tax_fee_policies (
    id                       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    city_code                VARCHAR(32)    NOT NULL,
    city_name                VARCHAR(100)   NOT NULL,
    powertrain_type          VARCHAR(24)    NOT NULL,
    registration_tax_rate    NUMERIC(5, 4)  NOT NULL,
    license_plate_fee_vnd    BIGINT         NOT NULL,
    inspection_fee_vnd       BIGINT         NOT NULL DEFAULT 340000,
    road_maintenance_fee_vnd BIGINT         NOT NULL DEFAULT 1560000,
    civil_insurance_fee_vnd  BIGINT         NOT NULL DEFAULT 480700,
    active                   BOOLEAN        NOT NULL DEFAULT TRUE,
    updated_at               TIMESTAMPTZ    NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_tax_fee_policies_city_powertrain UNIQUE (city_code, powertrain_type),
    CONSTRAINT chk_tax_fee_policies_powertrain CHECK (powertrain_type IN ('ICE', 'HYBRID', 'PHEV', 'BEV')),
    CONSTRAINT chk_tax_fee_policies_rate CHECK (registration_tax_rate >= 0 AND registration_tax_rate <= 1),
    CONSTRAINT chk_tax_fee_policies_fees CHECK (
        license_plate_fee_vnd >= 0
        AND inspection_fee_vnd >= 0
        AND road_maintenance_fee_vnd >= 0
        AND civil_insurance_fee_vnd >= 0
    )
);
