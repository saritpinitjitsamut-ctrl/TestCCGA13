BEGIN;

ALTER TABLE public.user_page_permissions
  DROP CONSTRAINT IF EXISTS user_page_permissions_page_key_check;

ALTER TABLE public.user_page_permissions
  ADD CONSTRAINT user_page_permissions_page_key_check
  CHECK (
    page_key ~ '^[A-Za-z0-9_-]+\.html$'
    OR page_key IN (
      'action_cancel_order',
      'action_delete_order',
      'action_decrease_stock',
      'data_access_profiles'
    )
  );

CREATE OR REPLACE FUNCTION public.current_user_has_action(p_action_key text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT public.current_user_is_ceo()
    OR EXISTS (
      SELECT 1
      FROM public.user_page_permissions permission
      WHERE permission.user_id = auth.uid()
        AND permission.page_key = p_action_key
        AND permission.can_access = true
    );
$$;

REVOKE ALL ON FUNCTION public.current_user_has_action(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.current_user_has_action(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.enforce_stock_order_action_permissions()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.tracking_status = 'ยกเลิก'
     AND NEW.tracking_status IS DISTINCT FROM OLD.tracking_status
     AND NOT public.current_user_has_action('action_cancel_order') THEN
    RAISE EXCEPTION 'ไม่มีสิทธิ์ยกเลิกออเดอร์';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_stock_orders_action_permissions ON public.stock_orders;
CREATE TRIGGER trg_stock_orders_action_permissions
BEFORE UPDATE OF tracking_status ON public.stock_orders
FOR EACH ROW
EXECUTE FUNCTION public.enforce_stock_order_action_permissions();

CREATE OR REPLACE FUNCTION public.enforce_stock_item_decrease_permission()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.quantity < OLD.quantity
     AND NOT public.current_user_has_action('action_decrease_stock') THEN
    RAISE EXCEPTION 'ไม่มีสิทธิ์ปรับสต็อกลดลง';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_stock_items_decrease_permission ON public.stock_items;
CREATE TRIGGER trg_stock_items_decrease_permission
BEFORE UPDATE OF quantity ON public.stock_items
FOR EACH ROW
EXECUTE FUNCTION public.enforce_stock_item_decrease_permission();

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS authenticated_all ON public.profiles;
DROP POLICY IF EXISTS profiles_read ON public.profiles;

CREATE POLICY profiles_read ON public.profiles
  FOR SELECT TO authenticated
  USING (
    id = auth.uid()
    OR public.current_user_has_action('data_access_profiles')
  );

ALTER TABLE public.user_page_permissions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "CEO manages page permissions" ON public.user_page_permissions;
DROP POLICY IF EXISTS "Users read own page permissions" ON public.user_page_permissions;

ALTER TABLE public.stock_orders ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS stock_orders_delete_by_permission ON public.stock_orders;
CREATE POLICY stock_orders_delete_by_permission ON public.stock_orders
  FOR DELETE TO authenticated
  USING (public.current_user_has_action('action_delete_order'));

COMMIT;

NOTIFY pgrst, 'reload schema';

SELECT tablename, policyname, cmd, qual, with_check
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN ('profiles', 'user_page_permissions', 'stock_orders')
ORDER BY tablename, policyname;
