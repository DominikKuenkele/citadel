-- migrate:up
-- Recency left the score: the date filters show what is new, and citations count per year,
-- the newer of two papers cited alike higher. Its weight goes to citations, which carry age now.
update score_weights c set weight = c.weight + r.weight
from score_weights r
where r.user_id = c.user_id and r.component = 'recency' and c.component = 'citations';
delete from score_weights where component = 'recency';
alter table score_weights drop constraint score_weights_component_check,
  add constraint score_weights_component_check check (component in ('topic', 'citations', 'authors', 'venue'));

-- migrate:down
alter table score_weights drop constraint score_weights_component_check,
  add constraint score_weights_component_check check (component in ('topic', 'recency', 'citations', 'authors', 'venue'));
