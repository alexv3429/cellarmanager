"""Exercise a two-session pairing/stock race in a disposable local Supabase DB.

This test installs synthetic fixtures and changes data in the selected container.
Reset the disposable local project after the run. Never point it at user data.
"""
import os
import pathlib, subprocess, sys, time

repo = pathlib.Path(__file__).resolve().parents[2]
if len(sys.argv) != 2 or not sys.argv[1].startswith('supabase_db_') or os.environ.get('CELLARMANAGER_DISPOSABLE_DATABASE') != '1':
 raise SystemExit('Set CELLARMANAGER_DISPOSABLE_DATABASE=1 and pass a disposable local supabase_db_ container name')
container = sys.argv[1]
base = ['docker','exec','-i',container,'psql','-X','-qAt','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-v','VERBOSITY=verbose']
def sql(statement, check=True):
 return subprocess.run(base,input=statement+'\n',text=True,capture_output=True,check=check,timeout=45)
def session():
 return subprocess.Popen(base,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,bufsize=1)
def command(proc, statement, marker):
 proc.stdin.write(statement+'\n\\echo '+marker+'\n');proc.stdin.flush(); lines=[]
 while True:
  line=proc.stdout.readline()
  if not line: raise RuntimeError('Session ended before '+marker+': '+proc.stderr.read())
  if line.strip()==marker:return lines
  lines.append(line.strip())

test=(repo/'supabase/tests/database/dish_reference_sources.test.sql').read_text()
fixture=(repo/'supabase/tests/fixtures/synthetic_model_support.inc').read_text()
test=test.replace('\\ir ../fixtures/synthetic_model_support.inc',fixture)
setup=test[:test.index("select set_config('test.shared_response_generation'")]
controller=worker=None
try:
 controller=session()
 command(controller, setup+'\ncommit;', 'SETUP_DONE')
 profile=command(controller,'select dish_key from chosen_profile;', 'PROFILE_DONE')[-1]
 if not profile or any(x not in 'abcdefghijklmnopqrstuvwxyz0123456789-' for x in profile): raise RuntimeError('Unexpected synthetic profile key')
 sql('''create function private.synthetic_pairing_response_barrier() returns trigger language plpgsql set search_path='' as $$begin
  if new.wine_id='bbd30000-0000-4000-8000-000000000020' and new.projection_type='pairing' and new.context_key like 'dish:%'
   then perform pg_catalog.pg_advisory_xact_lock(812346); end if; return new; end$$;
  create trigger synthetic_pairing_response_barrier before insert on public.wine_enrichment_projections
   for each row execute function private.synthetic_pairing_response_barrier();''')
 command(controller,'select pg_advisory_lock(812346);','BARRIER_HELD')
 query=f"""set application_name='synthetic-pairing-response-race';
 set request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001'; set role authenticated;
 select public.get_dinner_pairing_with_origin('bbd30000-0000-4000-8000-000000000010','{profile}',null,null,'rich',
 array['bbd30000-0000-4000-8000-000000000040'::uuid],3,null);"""
 worker=subprocess.Popen(base+['-c',query],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
 for _ in range(250):
  if worker.poll() is not None: raise RuntimeError('Comparison ended before barrier: '+worker.stderr.read())
  active=sql("select count(*) from pg_stat_activity where application_name='synthetic-pairing-response-race' and wait_event='advisory'").stdout.strip()
  if active!='0':break
  time.sleep(0.1)
 else: raise RuntimeError('Comparison did not reach the barrier')
 changed=sql("update public.holdings set held_quantity=1 where wine_id='bbd30000-0000-4000-8000-000000000020' and location_id='bbd30000-0000-4000-8000-000000000050' returning held_quantity;")
 if changed.stdout.strip()!='1':raise RuntimeError('Synthetic reservation did not commit')
 command(controller,'select pg_advisory_unlock(812346);','BARRIER_RELEASED')
 out,err=worker.communicate(timeout=45)
 if worker.returncode==0 or '40001' not in err: raise RuntimeError('Expected retryable 40001, received '+str(worker.returncode)+' '+out+' '+err)
 print('PASS: independent committed reservation caused the in-flight comparison to reject with 40001')
 actual=sql("select quantity,held_quantity from public.holdings where wine_id='bbd30000-0000-4000-8000-000000000020' and location_id='bbd30000-0000-4000-8000-000000000050'").stdout.strip()
 if actual!='1|1':raise RuntimeError('Committed reservation was not preserved: '+actual)
 meals=sql("select count(*) from public.wine_enrichment_projections where wine_id='bbd30000-0000-4000-8000-000000000020' and context_key like 'dish:%'").stdout.strip()
 if meals!='0':raise RuntimeError('Rejected comparison left a meal projection: '+meals)
 print('PASS: reservation remains 1 of 1 and failed comparison left no meal projection')
finally:
 if controller:
  try: controller.stdin.write('rollback; select pg_advisory_unlock_all();\\q\n');controller.stdin.flush();controller.communicate(timeout=5)
  except Exception:controller.kill();controller.communicate()
 try:sql('drop trigger if exists synthetic_pairing_response_barrier on public.wine_enrichment_projections; drop function if exists private.synthetic_pairing_response_barrier();')
 except Exception as exc:print('Synthetic cleanup issue:',exc,file=sys.stderr)
