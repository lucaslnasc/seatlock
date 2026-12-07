CREATE TABLE venues
(
    id   uuid PRIMARY KEY DEFAULT uuidv7(),
    name text NOT NULL,
    city text NOT NULL
);

CREATE TABLE sectors
(
    id       uuid PRIMARY KEY DEFAULT uuidv7(),
    venue_id uuid NOT NULL REFERENCES venues (id),
    name     text NOT NULL,
    CONSTRAINT uq_sectors_venue_name UNIQUE (venue_id, name)
);

CREATE TABLE seats
(
    id        uuid PRIMARY KEY DEFAULT uuidv7(),
    sector_id uuid    NOT NULL REFERENCES sectors (id),
    row_label text    NOT NULL,
    number    integer NOT NULL,
    CONSTRAINT uq_seats_sector_row_number UNIQUE (sector_id, row_label, number),
    CONSTRAINT ck_seats_number_positive CHECK ( number > 0 )
);

CREATE TABLE events
(
    id          uuid PRIMARY KEY DEFAULT uuidv7(),
    title       text NOT NULL,
    description text
);

CREATE TABLE showtimes
(
    id        uuid PRIMARY KEY DEFAULT uuidv7(),
    event_id  uuid        NOT NULL REFERENCES events (id),
    venue_id  uuid        NOT NULL REFERENCES venues (id),
    starts_at timestamptz NOT NULL
);

CREATE INDEX ix_showtimes_event_id ON showtimes (event_id);
CREATE INDEX ix_showtimes_venue_id ON showtimes (venue_id);

CREATE TABLE showtime_prices
(
    showtime_id uuid   NOT NULL REFERENCES showtimes (id),
    sector_id   uuid   NOT NULL REFERENCES sectors (id),
    price_cents bigint NOT NULL,
    CONSTRAINT pk_showtime_prices PRIMARY KEY (showtime_id, sector_id),
    CONSTRAINT ck_showtime_prices_price_positive CHECK ( price_cents > 0 )
);

CREATE INDEX ix_showtime_prices_sector_id ON showtime_prices (sector_id);
