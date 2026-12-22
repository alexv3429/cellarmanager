begin;
create function pg_temp.ref(i int) returns uuid language sql immutable as $$
  select ('cb8a0000-5527-4e00-b203-'||lpad(i::text,12,'0'))::uuid
$$;
create function pg_temp.require_accepted(result text) returns void language plpgsql as $$
begin
  if result is distinct from 'ACCEPTED' then
    raise exception 'Synthetic fixture operation was not accepted: %', result;
  end if;
end
$$;
insert into auth.users(id,email) values (pg_temp.ref(1),'release-fixture@example.test');
insert into public.households(id,name) values (pg_temp.ref(10),'Disposable inventory');
insert into public.household_members(household_id,user_id,role) values (pg_temp.ref(10),pg_temp.ref(1),'owner');
insert into public.devices(id,household_id,user_id,name) values(pg_temp.ref(11),pg_temp.ref(10),pg_temp.ref(1),'Synthetic tablet');
insert into public.cellars(id,household_id,name) values (pg_temp.ref(20),pg_temp.ref(10),'East');
insert into public.locations(id,household_id,cellar_id,code) values (pg_temp.ref(30),pg_temp.ref(10),pg_temp.ref(20),'C2');
set local role authenticated;
set local request.jwt.claim.sub='cb8a0000-5527-4e00-b203-000000000001';
select pg_temp.require_accepted(operation_status) from public.apply_add_inventory_operation(
  pg_temp.ref(50),pg_temp.ref(10),pg_temp.ref(11),pg_temp.ref(40),
  'Swift Current', 'Slate', 2019, 'red','East','South',750,pg_temp.ref(30),3,'2026-03-17T17:21:29Z');
commit;

begin;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
  (pg_temp.ref(41),pg_temp.ref(10),'Synthetic producer B','Second',2016,'white',750),
  (pg_temp.ref(42),pg_temp.ref(10),'Synthetic producer C','Third',2022,'rose',1500),
  (pg_temp.ref(43),pg_temp.ref(10),'Synthetic producer D','Fourth',2012,'red',375);
set local role authenticated;
set local request.jwt.claim.sub='cb8a0000-5527-4e00-b203-000000000001';
select pg_temp.require_accepted(operation_status) from public.apply_inventory_operation(pg_temp.ref(51),pg_temp.ref(10),pg_temp.ref(11),
  'ADD',pg_temp.ref(41),null,pg_temp.ref(30),2,'2026-03-17T17:22:00Z',null);
select pg_temp.require_accepted(operation_status) from public.apply_inventory_operation(pg_temp.ref(52),pg_temp.ref(10),pg_temp.ref(11),
  'ADD',pg_temp.ref(42),null,pg_temp.ref(30),4,'2026-03-17T17:23:00Z',null);
select pg_temp.require_accepted(operation_status) from public.apply_inventory_operation(pg_temp.ref(53),pg_temp.ref(10),pg_temp.ref(11),
  'ADD',pg_temp.ref(43),null,pg_temp.ref(30),1,'2026-03-17T17:24:00Z',null);
commit;
