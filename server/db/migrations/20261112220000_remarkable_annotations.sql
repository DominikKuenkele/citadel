-- migrate:up
alter table paper_files
  drop constraint paper_files_kind_check,
  add constraint paper_files_kind_check check (kind in ('pdf', 'remarkable')),
  drop constraint paper_files_source_check,
  add constraint paper_files_source_check check (source in ('anthology', 'arxiv', 'upload', 'remarkable')),
  add column annotates text,
  add constraint paper_files_annotates_check check ((kind = 'remarkable') = (annotates is not null)),
  add column rendered text,
  add constraint paper_files_rendered_check check (kind = 'remarkable' or rendered is null),
  add column render_failed boolean not null default false;

-- migrate:down
delete from paper_files where kind = 'remarkable';
alter table paper_files
  drop column render_failed,
  drop constraint paper_files_rendered_check,
  drop column rendered,
  drop constraint paper_files_annotates_check,
  drop column annotates,
  drop constraint paper_files_source_check,
  add constraint paper_files_source_check check (source in ('anthology', 'arxiv', 'upload')),
  drop constraint paper_files_kind_check,
  add constraint paper_files_kind_check check (kind = 'pdf');
