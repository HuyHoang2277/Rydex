# Thiết kế Cơ sở Dữ liệu — Rydex (V1: Core Dealership 3NF)

Tài liệu đặc tả thiết kế CSDL đợt 1 (`V1__init_core_catalog.sql`) cho nền tảng bán xe ô tô mới đa hãng **Rydex**, sử dụng **PostgreSQL 18** và quản lý phiên bản bằng **Flyway**.

---

## 1. Nguyên tắc Thiết kế

1. **Chuẩn hóa 3NF cho miền nghiệp vụ Ô tô**:
   - Tách rõ **4 tầng dữ liệu**: `brands` (Hãng) -> `car_models` (Dòng xe) -> `car_variants` (Phiên bản/Trim) -> `vehicle_units` (Từng chiếc xe vật lý có số khung **VIN** duy nhất).
   - Tách riêng `variant_colors` và `variant_media`: không lặp lại tên màu/phụ phí màu trên nhiều ảnh, đồng thời cho phép `vehicle_units.color_id` tạo **khóa ngoại thật (Foreign Key)** đảm bảo toàn vẹn tham chiếu.
2. **Single-Store vận hành gọn, Branch-Ready mở rộng dễ**:
   - Giai đoạn đầu chỉ cần 1 dòng trong `branches` (Showroom chính).
   - Khi mở rộng lên nhiều chi nhánh, chỉ cần thêm dòng mới vào `branches` — toàn bộ kho xe (`vehicle_units`), lịch lái thử và đơn cọc đã có sẵn `branch_id`, không phải chỉnh sửa cấu trúc bảng.
3. **Tận dụng thế mạnh PostgreSQL 18**:
   - `UUID` (`gen_random_uuid()`) làm khóa chính: không lộ số thứ tự bản ghi, dễ mở rộng phân tán.
   - `JSONB` + `GIN Index` cho `car_variants.specifications`: lưu linh hoạt thông số khác nhau giữa xe xăng (`ICE`), `HYBRID` và xe thuần điện (`BEV`) mà vẫn lọc nhanh.
   - **Partial Unique Index**: bảo đảm mỗi phiên bản xe có tối đa 1 màu mặc định (`is_default = TRUE`) và mỗi số VIN không bao giờ trùng.
   - `pg_trgm` + `unaccent`: hỗ trợ tìm kiếm tiếng Việt không dấu & gõ gần đúng ngay trong PostgreSQL.
4. **Tiền tệ & Thời gian**:
   - Tiền VNĐ dùng `BIGINT` (số nguyên VNĐ, tránh sai số dấu phẩy động).
   - Thời gian dùng `TIMESTAMPTZ` (có múi giờ).

---

## 2. Sơ đồ ERD — Migration V1 (8 bảng)

```mermaid
erDiagram
    BRANDS ||--o{ CAR_MODELS : manufactures
    CAR_MODELS ||--o{ CAR_VARIANTS : has_trims
    CAR_VARIANTS ||--o{ VARIANT_COLORS : offers_colors
    CAR_VARIANTS ||--o{ VARIANT_MEDIA : displays_media
    VARIANT_COLORS ||--o{ VARIANT_MEDIA : "color hero or exterior photos"
    CAR_VARIANTS ||--o{ VEHICLE_UNITS : "physical VIN units"
    VARIANT_COLORS ||--o{ VEHICLE_UNITS : painted_in
    BRANCHES ||--o{ VEHICLE_UNITS : stocks

    BRANCHES {
        uuid id PK
        varchar code UK
        varchar name
        varchar city_code
        varchar city_name
        varchar address
        varchar phone
        varchar email
        varchar opening_hours
        numeric latitude
        numeric longitude
        boolean is_headquarters
        boolean active
        timestamptz created_at
        timestamptz updated_at
    }

    BRANDS {
        uuid id PK
        varchar name UK
        varchar slug UK
        varchar country
        varchar logo_url
        text description
        int sort_order
        boolean active
        timestamptz created_at
        timestamptz updated_at
    }

    CAR_MODELS {
        uuid id PK
        uuid brand_id FK
        varchar name
        varchar slug UK
        varchar body_type
        varchar segment
        int seat_count
        text summary
        boolean active
        timestamptz created_at
        timestamptz updated_at
    }

    CAR_VARIANTS {
        uuid id PK
        uuid model_id FK
        varchar name
        varchar slug UK
        int model_year
        varchar origin
        varchar powertrain_type
        varchar transmission
        varchar drivetrain
        bigint base_price_vnd
        bigint deposit_amount_vnd
        jsonb specifications
        jsonb highlights
        boolean featured
        boolean active
        timestamptz created_at
        timestamptz updated_at
    }

    VARIANT_COLORS {
        uuid id PK
        uuid variant_id FK
        varchar color_code
        varchar color_name
        varchar hex_color
        varchar paint_finish
        bigint surcharge_vnd
        boolean is_default
        int sort_order
    }

    VARIANT_MEDIA {
        uuid id PK
        uuid variant_id FK
        uuid color_id FK
        varchar media_type
        varchar asset_url
        varchar alt_text
        boolean is_primary
        int sort_order
        timestamptz created_at
    }

    VEHICLE_UNITS {
        uuid id PK
        uuid variant_id FK
        uuid branch_id FK
        uuid color_id FK
        varchar vin UK
        varchar engine_number UK
        varchar interior_color
        int manufacture_year
        varchar unit_purpose
        varchar status
        bigint import_cost_vnd
        date arrival_date
        bigint version
        timestamptz created_at
        timestamptz updated_at
    }

    TAX_FEE_POLICIES {
        uuid id PK
        varchar city_code
        varchar city_name
        varchar powertrain_type
        numeric registration_tax_rate
        bigint license_plate_fee_vnd
        bigint inspection_fee_vnd
        bigint road_maintenance_fee_vnd
        bigint civil_insurance_fee_vnd
        boolean active
        timestamptz updated_at
    }
```

---

## 3. Chi tiết Từ điển Dữ liệu (Data Dictionary)

### 3.1. `branches` — Showroom / Chi nhánh
| Cột | Kiểu | Ràng buộc | Mô tả |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Khóa chính |
| `code` | `VARCHAR(32)` | `NOT NULL, UNIQUE` | Mã showroom (`RYDEX-HN-01`) |
| `name` | `VARCHAR(160)` | `NOT NULL` | Tên showroom |
| `city_code` | `VARCHAR(32)` | `NOT NULL` | Mã khu vực (`HN`, `HCM`, `DN`...) |
| `city_name` | `VARCHAR(100)` | `NOT NULL` | Tên tỉnh/thành phố |
| `address` | `VARCHAR(300)` | `NOT NULL` | Địa chỉ |
| `phone` | `VARCHAR(32)` | `NOT NULL` | Hotline |
| `email` | `VARCHAR(120)` | `NULL` | Email liên hệ |
| `opening_hours` | `VARCHAR(120)` | `DEFAULT '08:00 - 20:00'` | Giờ hoạt động |
| `latitude`, `longitude` | `NUMERIC(10,7)` | `NULL` | Tọa độ GPS (sẵn sàng mở rộng tìm chi nhánh gần nhất) |
| `is_headquarters` | `BOOLEAN` | `NOT NULL, DEFAULT FALSE` | Đánh dấu trụ sở chính (Partial Unique Index: chỉ 1 HQ đang active) |
| `active` | `BOOLEAN` | `NOT NULL, DEFAULT TRUE` | Trạng thái hoạt động |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | Audit thời gian |

### 3.2. `brands` — Hãng xe
| Cột | Kiểu | Ràng buộc | Mô tả |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Khóa chính |
| `name` | `VARCHAR(100)` | `NOT NULL, UNIQUE` | Tên hãng (`Toyota`, `Mazda`, `VinFast`...) |
| `slug` | `VARCHAR(100)` | `NOT NULL, UNIQUE` | URL slug (`toyota`, `mercedes-benz`) |
| `country` | `VARCHAR(80)` | `NOT NULL` | Quốc gia thương hiệu |
| `logo_url` | `VARCHAR(500)` | `NULL` | Đường dẫn ảnh logo |
| `description` | `TEXT` | `NULL` | Mô tả ngắn |
| `sort_order` | `INT` | `NOT NULL, DEFAULT 0` | Thứ tự hiển thị |
| `active` | `BOOLEAN` | `NOT NULL, DEFAULT TRUE` | Ẩn/hiện |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | Audit thời gian |

### 3.3. `car_models` — Dòng xe
| Cột | Kiểu | Ràng buộc | Mô tả |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Khóa chính |
| `brand_id` | `UUID` | `NOT NULL, FK -> brands(id)` | Hãng sản xuất (`ON DELETE RESTRICT`) |
| `name` | `VARCHAR(120)` | `NOT NULL` | Tên dòng xe (`CX-5`, `Camry`, `VF 8`) |
| `slug` | `VARCHAR(140)` | `NOT NULL, UNIQUE` | URL slug (`mazda-cx-5`) |
| `body_type` | `VARCHAR(32)` | `NOT NULL, CHECK` | `SEDAN`, `SUV`, `CROSSOVER`, `MPV`, `HATCHBACK`, `COUPE`, `PICKUP` |
| `segment` | `VARCHAR(32)` | `NOT NULL, CHECK` | `A`, `B`, `C`, `D`, `E`, `LUXURY`, `PERFORMANCE` |
| `seat_count` | `INT` | `NOT NULL, CHECK(2..16)` | Số chỗ ngồi |
| `summary` | `TEXT` | `NULL` | Giới thiệu tổng quan dòng xe |
| `active` | `BOOLEAN` | `NOT NULL, DEFAULT TRUE` | Ẩn/hiện |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | Audit thời gian |

*Ràng buộc thêm*: `UNIQUE (brand_id, name)`.

### 3.4. `car_variants` — Phiên bản xe (Trim / SKU)
| Cột | Kiểu | Ràng buộc | Mô tả |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Khóa chính |
| `model_id` | `UUID` | `NOT NULL, FK -> car_models(id)` | Thuộc dòng xe (`ON DELETE RESTRICT`) |
| `name` | `VARCHAR(160)` | `NOT NULL` | Tên phiên bản (`2.5 Signature Exclusive AWD`) |
| `slug` | `VARCHAR(180)` | `NOT NULL, UNIQUE` | URL chi tiết phiên bản |
| `model_year` | `INT` | `NOT NULL, CHECK(2020..2035)` | Đời xe (Model Year) |
| `origin` | `VARCHAR(16)` | `NOT NULL, CHECK` | `CKD` (Lắp ráp trong nước) hoặc `CBU` (Nhập khẩu nguyên chiếc) |
| `powertrain_type` | `VARCHAR(24)` | `NOT NULL, CHECK` | `ICE`, `HYBRID`, `PHEV`, `BEV` |
| `transmission` | `VARCHAR(80)` | `NOT NULL` | Hộp số (`e-CVT`, `6AT`, `9G-TRONIC`, `Đơn cấp EV`) |
| `drivetrain` | `VARCHAR(16)` | `NOT NULL, CHECK` | `FWD`, `RWD`, `AWD`, `4WD` |
| `base_price_vnd` | `BIGINT` | `NOT NULL, CHECK(> 0)` | Giá niêm yết (VNĐ) |
| `deposit_amount_vnd` | `BIGINT` | `NOT NULL, CHECK(> 0)` | Tiền đặt cọc giữ xe mặc định (VNĐ) |
| `specifications` | `JSONB` | `NOT NULL, DEFAULT '{}'` | Thông số kỹ thuật động (đánh `GIN Index`) |
| `highlights` | `JSONB` | `NOT NULL, DEFAULT '[]'` | Danh sách điểm nổi bật |
| `featured` | `BOOLEAN` | `NOT NULL, DEFAULT FALSE` | Đánh dấu xe nổi bật |
| `active` | `BOOLEAN` | `NOT NULL, DEFAULT TRUE` | Đang mở bán / ngừng bán |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | Audit thời gian |

*Ràng buộc thêm*: `UNIQUE (model_id, name, model_year)`.

### 3.5. `variant_colors` — Tùy chọn màu sơn ngoại thất
| Cột | Kiểu | Ràng buộc | Mô tả |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Khóa chính |
| `variant_id` | `UUID` | `NOT NULL, FK -> car_variants(id) ON DELETE CASCADE` | Phiên bản xe |
| `color_code` | `VARCHAR(40)` | `NOT NULL` | Mã màu hãng (`SOUL_RED_CRYSTAL`) |
| `color_name` | `VARCHAR(80)` | `NOT NULL` | Tên màu hiển thị (`Đỏ Soul Red Crystal`) |
| `hex_color` | `VARCHAR(16)` | `NOT NULL` | Mã màu HEX hiển thị Color Swatch & ánh nền studio |
| `paint_finish` | `VARCHAR(24)` | `NOT NULL, CHECK` | `SOLID`, `METALLIC`, `PEARL`, `MATTE` |
| `surcharge_vnd` | `BIGINT` | `NOT NULL, DEFAULT 0, CHECK(>= 0)` | Phụ phí màu sơn đặc biệt |
| `is_default` | `BOOLEAN` | `NOT NULL, DEFAULT FALSE` | Màu mặc định khi mở trang xe |
| `sort_order` | `INT` | `NOT NULL, DEFAULT 0` | Thứ tự hiển thị |

*Ràng buộc thêm*: `UNIQUE (variant_id, color_code)` và Partial Unique Index `UNIQUE (variant_id) WHERE is_default = TRUE`.

### 3.6. `variant_media` — Ảnh Studio theo màu, Gallery Ngoại/Nội thất & Brochure
| Cột | Kiểu | Ràng buộc | Mô tả |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Khóa chính |
| `variant_id` | `UUID` | `NOT NULL, FK -> car_variants(id) ON DELETE CASCADE` | Phiên bản xe |
| `color_id` | `UUID` | `NULL, FK -> variant_colors(id) ON DELETE SET NULL` | Gắn màu cụ thể (bắt buộc với `COLOR_HERO`, `NULL` với `INTERIOR` / `BROCHURE_PDF`) |
| `media_type` | `VARCHAR(24)` | `NOT NULL, CHECK` | `COLOR_HERO`, `EXTERIOR`, `INTERIOR`, `BROCHURE_PDF` |
| `asset_url` | `VARCHAR(600)` | `NOT NULL` | Đường dẫn ảnh/file |
| `alt_text` | `VARCHAR(200)` | `NULL` | Mô tả ảnh |
| `is_primary` | `BOOLEAN` | `NOT NULL, DEFAULT FALSE` | Ảnh đại diện chính của phiên bản |
| `sort_order` | `INT` | `NOT NULL, DEFAULT 0` | Thứ tự hiển thị |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL` | Thời điểm thêm |

*Ràng buộc thêm*: `CHECK (media_type <> 'COLOR_HERO' OR color_id IS NOT NULL)` và Partial Unique Index đảm bảo mỗi `(variant_id, color_id)` chỉ có 1 ảnh `COLOR_HERO`.

### 3.7. `vehicle_units` — Kho xe vật lý theo số khung VIN
| Cột | Kiểu | Ràng buộc | Mô tả |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Khóa chính |
| `variant_id` | `UUID` | `NOT NULL, FK -> car_variants(id)` | Phiên bản xe |
| `branch_id` | `UUID` | `NOT NULL, FK -> branches(id)` | Showroom đang lưu giữ xe |
| `color_id` | `UUID` | `NOT NULL, FK -> variant_colors(id)` | Màu ngoại thất thật của xe |
| `vin` | `VARCHAR(32)` | `NOT NULL, UNIQUE` | Số khung VIN duy nhất |
| `engine_number` | `VARCHAR(64)` | `NOT NULL, UNIQUE` | Số máy duy nhất |
| `interior_color` | `VARCHAR(80)` | `NOT NULL` | Màu/chất liệu nội thất |
| `manufacture_year` | `INT` | `NOT NULL, CHECK(2020..2035)` | Năm sản xuất thực tế |
| `unit_purpose` | `VARCHAR(24)` | `NOT NULL, CHECK` | `FOR_SALE` (xe bán mới), `DEMO_TEST_DRIVE` (xe lái thử) |
| `status` | `VARCHAR(32)` | `NOT NULL, CHECK` | `IN_STOCK`, `HOLD_PENDING_PAYMENT`, `RESERVED_FOR_CUSTOMER`, `CONTRACT_SIGNED`, `DELIVERED`, `IN_TRANSIT`, `MAINTENANCE` |
| `import_cost_vnd` | `BIGINT` | `NULL, CHECK(> 0)` | Giá vốn nhập xe (chỉ hiển thị cho Admin tính biên lợi nhuận gộp) |
| `arrival_date` | `DATE` | `NOT NULL, DEFAULT CURRENT_DATE` | Ngày nhập kho (tính tuổi tồn kho — Stock Aging) |
| `version` | `BIGINT` | `NOT NULL, DEFAULT 0` | Optimistic Locking chống đặt cọc trùng 1 số VIN |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | Audit thời gian |

### 3.8. `tax_fee_policies` — Biểu thuế phí lăn bánh
| Cột | Kiểu | Ràng buộc | Mô tả |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Khóa chính |
| `city_code` | `VARCHAR(32)` | `NOT NULL` | `HN`, `HCM`, `OTHER` |
| `city_name` | `VARCHAR(100)` | `NOT NULL` | Tên khu vực |
| `powertrain_type` | `VARCHAR(24)` | `NOT NULL, CHECK` | `ICE`, `HYBRID`, `PHEV`, `BEV` |
| `registration_tax_rate` | `NUMERIC(5,4)` | `NOT NULL, CHECK(0..1)` | Lệ phí trước bạ (`0.1200` = 12%, `0.0000` = 0%) |
| `license_plate_fee_vnd` | `BIGINT` | `NOT NULL, CHECK(>= 0)` | Phí cấp biển số |
| `inspection_fee_vnd` | `BIGINT` | `NOT NULL, CHECK(>= 0)` | Phí đăng kiểm |
| `road_maintenance_fee_vnd` | `BIGINT` | `NOT NULL, CHECK(>= 0)` | Phí bảo trì đường bộ 1 năm |
| `civil_insurance_fee_vnd` | `BIGINT` | `NOT NULL, CHECK(>= 0)` | Bảo hiểm TNDS bắt buộc |
| `active` | `BOOLEAN` | `NOT NULL, DEFAULT TRUE` | Đang áp dụng |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | Lần cập nhật gần nhất |

*Ràng buộc thêm*: `UNIQUE (city_code, powertrain_type)`.

---

## 4. Lộ trình các Migration tiếp theo (thêm dần khi code tới)

- **`V2`**: Seed dữ liệu mẫu showroom (1 chi nhánh HQ, 5–6 hãng xe phổ biến tại VN, phiên bản, màu sắc, ảnh, xe VIN và bảng thuế phí).
- **`V3`**: IAM & RBAC (`users`, `staff_profiles`, `refresh_tokens`).
- **`V4`**: Nghiệp vụ Lái thử & Đặt cọc (`test_drive_bookings` kèm `EXCLUDE USING gist`, `deposit_orders`, `payment_transactions`, `order_status_history`).
- **`V5`**: Mở rộng Đa chi nhánh, Async & AI (`inventory_transfers`, `outbox_events`, `ai_knowledge_chunks` dùng `pgvector`).
