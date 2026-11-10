-- migrate:up
-- Whether a date known to a precision ('day', 'month' or 'year') lies wholly before another
-- day: an Anthology volume of May 2021 is earlier than a preprint of June 2021, but not
-- than one of 20 May.
create function wholly_before(day date, date_precision text, other date) returns boolean
language sql immutable parallel safe
return day + case date_precision when 'year' then interval '1 year' when 'month' then interval '1 month' else interval '1 day' end <= other;

-- migrate:down
drop function wholly_before;
