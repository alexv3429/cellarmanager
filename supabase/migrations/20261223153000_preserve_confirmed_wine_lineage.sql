-- A bottle size or vintage edit invalidates release-specific advice, but does
-- not undo a confirmed producer/cuvee identity. Follow only stored parentage;
-- changing a discriminating label, color or place still clears the link.
begin;
create or replace function private.invalidate_changed_wine_reference()
returns trigger language plpgsql security definer set search_path='' as $$
declare parent_product uuid; parent_release uuid;
begin
  if new.wine_reference_id is null then return new; end if;
  if private.normalize_wine_reference_text(new.producer) is distinct from private.normalize_wine_reference_text(old.producer)
    or private.normalize_wine_reference_text(new.cuvee) is distinct from private.normalize_wine_reference_text(old.cuvee)
    or private.normalize_wine_reference_text(new.color) is distinct from private.normalize_wine_reference_text(old.color)
    or private.normalize_wine_reference_text(new.appellation) is distinct from private.normalize_wine_reference_text(old.appellation)
    or private.normalize_wine_reference_text(new.area) is distinct from private.normalize_wine_reference_text(old.area) then
    new.wine_reference_id:=null; new.wine_reference_type:=null; return new;
  end if;
  if new.vintage is not distinct from old.vintage and new.format_ml is not distinct from old.format_ml then return new; end if;
  -- Never treat a different reference submitted in the same edit as an
  -- already confirmed ancestor of the old one.
  if (new.wine_reference_id,new.wine_reference_type) is distinct from (old.wine_reference_id,old.wine_reference_type) then
    new.wine_reference_id:=null; new.wine_reference_type:=null; return new;
  end if;
  if old.wine_reference_type in ('producer','product') then return new; end if;
  if old.wine_reference_type='release' then
    if new.vintage is not distinct from old.vintage then return new; end if;
    select product_id into parent_product from public.wine_reference_releases where id=old.wine_reference_id;
  elsif old.wine_reference_type='package' then
    select r.id,r.product_id into parent_release,parent_product from public.wine_reference_packages p
      join public.wine_reference_releases r on r.id=p.release_id where p.id=old.wine_reference_id;
    if new.vintage is not distinct from old.vintage and parent_release is not null then
      new.wine_reference_id:=parent_release; new.wine_reference_type:='release'; return new;
    end if;
  end if;
  new.wine_reference_id:=parent_product;
  new.wine_reference_type:=case when parent_product is not null then 'product' else null end;
  return new;
end $$;
revoke all on function private.invalidate_changed_wine_reference() from public,anon,authenticated,powersync_role,service_role;
commit;
