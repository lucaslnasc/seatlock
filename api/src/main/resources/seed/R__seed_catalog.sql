INSERT INTO venues (id, name, city)
VALUES ('a0000000-0000-0000-0000-000000000001', 'Arena Demo', 'São Paulo') ON CONFLICT (id) DO NOTHING;

INSERT INTO sectors (id, venue_id, name)
VALUES ('b0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'Plateia'),
       ('b0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000001',
        'Camarote') ON CONFLICT (id) DO NOTHING;

-- Plateia: rows A-C x 5 seats = 15
INSERT INTO seats (sector_id, row_label, number)
SELECT 'b0000000-0000-0000-0000-000000000001', r.row_label, n.number
FROM (VALUES ('A'), ('B'), ('C')) AS r(row_label)
         CROSS JOIN generate_series(1, 5) AS n(number)
    ON CONFLICT (sector_id, row_label, number) DO NOTHING;

-- Camarote: row A x 5 seats = 5
INSERT INTO seats (sector_id, row_label, number)
SELECT 'b0000000-0000-0000-0000-000000000002', 'A', n.number
FROM generate_series(1, 5) AS n(number) ON CONFLICT (sector_id, row_label, number) DO NOTHING;

INSERT INTO events (id, title, description)
VALUES ('c0000000-0000-0000-0000-000000000001', 'Show de Demonstração',
        'Evento fictício para desenvolvimento e testes.') ON CONFLICT (id) DO NOTHING;

-- Dates are relative to the first load, so the future showtimes are future when the database is created.
INSERT INTO showtimes (id, event_id, venue_id, starts_at)
VALUES ('d0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001',
        'a0000000-0000-0000-0000-000000000001', now() + interval '30 days'), -- on sale
       ('d0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000001',
        'a0000000-0000-0000-0000-000000000001', now() + interval '30 days'), -- missing a sector price (RN05)
       ('d0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-000000000001',
        'a0000000-0000-0000-0000-000000000001', now() - interval '1 day')    -- past (RN04)
    ON CONFLICT (id) DO NOTHING;

-- Prices in cents. The past showtime has full prices so that only the date makes it unavailable (RN04).
INSERT INTO showtime_prices (showtime_id, sector_id, price_cents)
VALUES ('d0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000001', 15000),
       ('d0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000002', 30000),
       ('d0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000001', 15000),
       ('d0000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-000000000001', 15000),
       ('d0000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-000000000002',
        30000) ON CONFLICT (showtime_id, sector_id) DO NOTHING;
