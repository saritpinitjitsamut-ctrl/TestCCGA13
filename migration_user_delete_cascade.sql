BEGIN;

ALTER TABLE public.user_page_permissions
  DROP CONSTRAINT IF EXISTS user_page_permissions_user_id_fkey;

ALTER TABLE public.user_page_permissions
  ADD CONSTRAINT user_page_permissions_user_id_fkey
  FOREIGN KEY (user_id)
  REFERENCES auth.users(id)
  ON DELETE CASCADE;

ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS profiles_id_fkey;

ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_id_fkey
  FOREIGN KEY (id)
  REFERENCES auth.users(id)
  ON DELETE CASCADE;

COMMIT;

NOTIFY pgrst, 'reload schema';

SELECT
  constraint_name,
  delete_rule
FROM information_schema.referential_constraints
WHERE constraint_schema = 'public'
  AND constraint_name IN (
    'profiles_id_fkey',
    'user_page_permissions_user_id_fkey'
  )
ORDER BY constraint_name;

