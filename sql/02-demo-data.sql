-- =====================================================================
-- Demo dataset for the Supabase Data Analyst Agent
-- Paste into Supabase SQL Editor and run. Idempotent (drops + recreates).
-- ~1,200 orders spanning 365 days ending today.
-- =====================================================================

DROP TABLE IF EXISTS public.demo_orders CASCADE;

CREATE TABLE public.demo_orders (
  order_id          BIGSERIAL PRIMARY KEY,
  order_date        DATE        NOT NULL,
  customer_id       INT         NOT NULL,
  customer_name     TEXT        NOT NULL,
  customer_country  TEXT        NOT NULL,
  customer_segment  TEXT        NOT NULL,           -- New / Returning / VIP
  channel           TEXT        NOT NULL,           -- Web / Mobile / Marketplace
  product_category  TEXT        NOT NULL,
  product_name      TEXT        NOT NULL,
  quantity          INT         NOT NULL,
  unit_price        NUMERIC(10,2) NOT NULL,
  discount_pct      NUMERIC(5,2) NOT NULL DEFAULT 0,
  total_amount      NUMERIC(12,2) NOT NULL,
  payment_method    TEXT        NOT NULL,
  order_status      TEXT        NOT NULL,
  shipping_cost     NUMERIC(8,2) NOT NULL DEFAULT 0
);

CREATE INDEX demo_orders_date_idx     ON public.demo_orders (order_date);
CREATE INDEX demo_orders_country_idx  ON public.demo_orders (customer_country);
CREATE INDEX demo_orders_category_idx ON public.demo_orders (product_category);
CREATE INDEX demo_orders_status_idx   ON public.demo_orders (order_status);

-- ---------------------------------------------------------------------
-- Seed 1,200 orders. Per-row random values drive weighted CASE picks.
-- This avoids planner tricks that can collapse CROSS JOIN LATERAL picks.
-- ---------------------------------------------------------------------
INSERT INTO public.demo_orders (
  order_date, customer_id, customer_name, customer_country, customer_segment,
  channel, product_category, product_name,
  quantity, unit_price, discount_pct, total_amount,
  payment_method, order_status, shipping_cost
)
SELECT
  order_date,
  customer_id,
  'Customer ' || lpad(customer_id::text, 4, '0'),
  customer_country,
  customer_segment,
  channel,
  product_category,
  CASE product_category
    WHEN 'Pharmaceuticals' THEN (ARRAY['Paracetamol 500mg','Amoxicillin 250mg','Ibuprofen 400mg','Metformin 850mg','Atorvastatin 20mg','Omeprazole 20mg'])[1 + floor(random()*6)::int]
    WHEN 'Medical Devices' THEN (ARRAY['Blood Pressure Monitor','Pulse Oximeter','Glucometer Kit','Digital Thermometer','Nebulizer'])[1 + floor(random()*5)::int]
    WHEN 'Skincare'        THEN (ARRAY['Vitamin C Serum','Hyaluronic Acid Cream','SPF 50 Sunscreen','Retinol Night Cream','Niacinamide Toner'])[1 + floor(random()*5)::int]
    WHEN 'Supplements'     THEN (ARRAY['Vitamin D3 1000IU','Omega 3 Fish Oil','Magnesium Citrate','Zinc Gluconate','Multivitamin Complex'])[1 + floor(random()*5)::int]
    WHEN 'Personal Care'   THEN (ARRAY['Hand Sanitizer 500ml','Antibacterial Soap','Mouthwash 1L','Toothpaste Whitening','Disposable Masks (50pk)'])[1 + floor(random()*5)::int]
    ELSE                        (ARRAY['Wheelchair Standard','Hospital Bed','CPAP Machine','Oxygen Concentrator','Mobility Walker'])[1 + floor(random()*5)::int]
  END AS product_name,
  quantity,
  unit_price,
  discount_pct,
  round((quantity * unit_price * (1 - discount_pct/100.0) + shipping_cost)::numeric, 2) AS total_amount,
  payment_method,
  order_status,
  shipping_cost
FROM (
  SELECT
    n,
    -- Date biased toward recent months
    (CURRENT_DATE - (floor(power(random(), 1.4) * 365))::int)::date AS order_date,
    -- 240 unique customers
    (1 + floor(random() * 240)::int) AS customer_id,
    -- Per-row random numbers for each weighted pick
    random() AS r_country,
    random() AS r_segment,
    random() AS r_channel,
    random() AS r_category,
    random() AS r_payment,
    random() AS r_status,
    random() AS r_disc,
    random() AS r_ship,
    random() AS r_price,
    (1 + floor(random()*5))::int AS quantity
  FROM generate_series(1, 1200) AS n
) g
CROSS JOIN LATERAL (
  SELECT
    CASE
      WHEN r_country < 0.22 THEN 'Saudi Arabia'
      WHEN r_country < 0.40 THEN 'UAE'
      WHEN r_country < 0.54 THEN 'Egypt'
      WHEN r_country < 0.66 THEN 'USA'
      WHEN r_country < 0.75 THEN 'Kuwait'
      WHEN r_country < 0.85 THEN 'Bahrain'
      WHEN r_country < 0.93 THEN 'UK'
      ELSE 'Jordan'
    END AS customer_country,
    CASE
      WHEN r_segment < 0.30 THEN 'New'
      WHEN r_segment < 0.85 THEN 'Returning'
      ELSE 'VIP'
    END AS customer_segment,
    CASE
      WHEN r_channel < 0.45 THEN 'Web'
      WHEN r_channel < 0.85 THEN 'Mobile'
      ELSE 'Marketplace'
    END AS channel,
    CASE
      WHEN r_category < 0.30 THEN 'Pharmaceuticals'
      WHEN r_category < 0.50 THEN 'Skincare'
      WHEN r_category < 0.68 THEN 'Medical Devices'
      WHEN r_category < 0.83 THEN 'Supplements'
      WHEN r_category < 0.93 THEN 'Personal Care'
      ELSE 'Equipment'
    END AS product_category,
    CASE
      WHEN r_payment < 0.55 THEN 'Card'
      WHEN r_payment < 0.75 THEN 'ApplePay'
      WHEN r_payment < 0.90 THEN 'PayPal'
      ELSE 'BankTransfer'
    END AS payment_method,
    CASE
      WHEN r_status < 0.82 THEN 'Completed'
      WHEN r_status < 0.89 THEN 'Pending'
      WHEN r_status < 0.95 THEN 'Refunded'
      ELSE 'Cancelled'
    END AS order_status,
    CASE WHEN r_disc < 0.70 THEN 0 ELSE round((5 + r_disc * 20)::numeric, 2) END AS discount_pct,
    CASE WHEN r_ship < 0.30 THEN 0 ELSE round((5 + r_ship * 25)::numeric, 2) END AS shipping_cost
) picks
CROSS JOIN LATERAL (
  SELECT
    round(
      CASE product_category
        WHEN 'Pharmaceuticals' THEN (45  + r_price * 175)
        WHEN 'Medical Devices' THEN (80  + r_price * 1420)
        WHEN 'Skincare'        THEN (25  + r_price * 155)
        WHEN 'Supplements'     THEN (18  + r_price * 77)
        WHEN 'Personal Care'   THEN (12  + r_price * 48)
        ELSE                        (250 + r_price * 3750)
      END::numeric,
      2
    ) AS unit_price
) price;

-- VIPs spend ~40% more per order
UPDATE public.demo_orders
SET unit_price   = round((unit_price * 1.4)::numeric, 2),
    total_amount = round((quantity * unit_price * 1.4 * (1 - discount_pct / 100.0) + shipping_cost)::numeric, 2)
WHERE customer_segment = 'VIP';

-- Sanity check
SELECT
  count(*)                    AS total_orders,
  count(DISTINCT customer_id) AS unique_customers,
  count(DISTINCT product_category) AS categories,
  count(DISTINCT customer_country) AS countries,
  min(order_date)             AS earliest,
  max(order_date)             AS latest,
  round(sum(total_amount), 2) AS gross_revenue
FROM public.demo_orders;

SELECT product_category, COUNT(*) AS rows, round(sum(total_amount),2) AS revenue
FROM public.demo_orders
GROUP BY product_category
ORDER BY revenue DESC;

-- Grant to readonly role if it exists
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'n8n_readonly') THEN
    EXECUTE 'GRANT SELECT ON public.demo_orders TO n8n_readonly';
  END IF;
END$$;
