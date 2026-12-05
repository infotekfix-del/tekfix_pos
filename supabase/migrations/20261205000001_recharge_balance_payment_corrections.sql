-- ============================================================================
-- QUICK RECHARGE: OWNER CORRECTIONS OF MORNING / CLOSING BALANCES AND
-- DISTRIBUTOR PAYMENTS (owner request 2026-12-05)
-- Snapshots and the distributor ledger stay immutable (tamper triggers). A
-- correction is a new recharge_acc_events row; every reader applies it:
--   * recharge_acc_correct_morning: current period's morning balance. The
--     unexplained amount moves by (new - old); classifications stay.
--   * recharge_acc_correct_closing: the last verified closing / reference,
--     only while the next period has no morning yet. Expected stays; the
--     variance moves by (new - old).
--   * recharge_acc_void_payment: deletes a plain distributor payment (not an
--     agent settlement): no longer paid, no longer in the Daily Register cash.
--     Once per payment.
--   * recharge_acc_distributor_entries: read of an account's ledger rows.
-- Readers replaced (same signatures): last_closing, period_state,
-- post_classified, excess, settlement, distributor_cash.
-- Owner only (edge function), reason + idempotency key, old and new values
-- kept in the event payload and the audit log. NOT TESTED (no Supabase CLI).
-- ============================================================================

-- 1. New event kinds.
DO $$
DECLARE c TEXT;
BEGIN
    FOR c IN
        SELECT conname FROM pg_constraint
        WHERE conrelid = 'public.recharge_acc_events'::regclass AND contype = 'c'
          AND pg_get_constraintdef(oid) LIKE '%kind%'
    LOOP
        EXECUTE format('ALTER TABLE public.recharge_acc_events DROP CONSTRAINT %I', c);
    END LOOP;
END $$;

ALTER TABLE public.recharge_acc_events ADD CONSTRAINT recharge_acc_events_kind_check
CHECK (kind IN (
    'agent_adjustment', 'agent_return', 'credit_reversal',
    'customer_refund', 'failed_reversal', 'commission_reversal',
    'recharge_correction', 'recharge_detail_edit',
    'morning_correction', 'closing_correction', 'payment_void'));

-- One void per payment (entry id kept in txn_key).
CREATE UNIQUE INDEX IF NOT EXISTS idx_acc_events_one_payment_void
ON public.recharge_acc_events (shop_id, txn_key)
WHERE kind = 'payment_void';

CREATE INDEX IF NOT EXISTS idx_acc_events_snapshot_corrections
ON public.recharge_acc_events (shop_id, txn_key, created_at DESC)
WHERE kind IN ('morning_correction', 'closing_correction');

-- 2. Effective balance of a snapshot: the latest correction, else the original.
CREATE OR REPLACE FUNCTION public.recharge_acc_effective_actual(
    p_shop_id TEXT, p_snapshot_id TEXT, p_original BIGINT
) RETURNS BIGINT AS $$
    SELECT COALESCE((
        SELECT e.amount_paise FROM public.recharge_acc_events e
        WHERE e.shop_id = p_shop_id AND e.txn_key = p_snapshot_id
          AND e.kind IN ('morning_correction', 'closing_correction')
        ORDER BY e.created_at DESC LIMIT 1), p_original);
$$ LANGUAGE sql STABLE;

-- 3. Last closing with its correction applied (every period reader uses it).
CREATE OR REPLACE FUNCTION public.recharge_acc_last_closing(p_shop_id TEXT, p_operator TEXT)
RETURNS public.recharge_period_snapshots AS $$
DECLARE
    v public.recharge_period_snapshots;
    v_eff BIGINT;
BEGIN
    SELECT * INTO v FROM public.recharge_period_snapshots
    WHERE shop_id = p_shop_id AND operator = lower(p_operator) AND kind IN ('closing', 'reference')
    ORDER BY created_at DESC
    LIMIT 1;
    IF v.snapshot_id IS NOT NULL THEN
        v_eff := public.recharge_acc_effective_actual(p_shop_id, v.snapshot_id, v.actual_paise);
        IF v.variance_paise IS NOT NULL THEN
            v.variance_paise := v.variance_paise + (v_eff - v.actual_paise);
        END IF;
        v.actual_paise := v_eff;
    END IF;
    RETURN v;
END;
$$ LANGUAGE plpgsql STABLE;

-- 4. Readers, now applying the corrections (bodies otherwise unchanged).

CREATE OR REPLACE FUNCTION public.recharge_acc_period_state(p_shop_id TEXT)
RETURNS JSONB AS $$
DECLARE
    v_op TEXT;
    v_prev public.recharge_period_snapshots;
    v_pid TEXT;
    v_morning public.recharge_period_snapshots;
    v_classified BIGINT;
    v_m_actual BIGINT;
    v_out JSONB := '[]'::jsonb;
BEGIN
    FOREACH v_op IN ARRAY ARRAY['airtel', 'jio', 'vi', 'bsnl'] LOOP
        v_prev := public.recharge_acc_last_closing(p_shop_id, v_op);
        v_pid := public.recharge_acc_period_id(v_op, v_prev.created_at);
        SELECT * INTO v_morning FROM public.recharge_period_snapshots
        WHERE shop_id = p_shop_id AND operator = v_op AND period_id = v_pid AND kind = 'morning';
        SELECT COALESCE(SUM(amount_paise * adjustment_sign), 0) INTO v_classified
        FROM public.recharge_wallet_logs
        WHERE shop_id = p_shop_id AND period_id = v_pid AND category IS NOT NULL
          AND wallet_id = public.recharge_acc_wallet_id(v_op);

        v_m_actual := public.recharge_acc_effective_actual(p_shop_id, v_morning.snapshot_id, v_morning.actual_paise);
        v_out := v_out || jsonb_build_object(
            'operator', v_op,
            'period_id', v_pid,
            'previous_closing', CASE WHEN v_prev.snapshot_id IS NULL THEN NULL ELSE jsonb_build_object(
                'actual_paise', v_prev.actual_paise,
                'kind', v_prev.kind,
                'snapshot_id', v_prev.snapshot_id,
                'at', v_prev.created_at,
                'period_id', v_prev.period_id) END,
            'morning', CASE WHEN v_morning.snapshot_id IS NULL THEN NULL ELSE jsonb_build_object(
                'morning_actual_paise', v_m_actual,
                'corrected', v_m_actual IS DISTINCT FROM v_morning.actual_paise,
                'at', v_morning.created_at,
                'unexplained_paise', v_morning.unexplained_paise + (v_m_actual - v_morning.actual_paise),
                'classified_paise', v_classified) END,
            'movements', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'kind', m.kind, 'amount_paise', m.amount_paise, 'at', m.at,
                    'reference_id', m.reference_id, 'pending', m.pending) ORDER BY m.at)
                FROM public.recharge_acc_movements(p_shop_id, v_op, v_prev.created_at, NULL) m), '[]'::jsonb)
        );
    END LOOP;
    RETURN jsonb_build_object('success', true, 'operators', v_out);
END;
$$ LANGUAGE plpgsql STABLE SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.recharge_acc_post_classified(
    p_shop_id TEXT, p_operator TEXT, p_category TEXT, p_amount_paise BIGINT, p_reason TEXT,
    p_transaction_date TIMESTAMPTZ, p_distributor_id TEXT,
    p_idempotency_key TEXT, p_staff_id TEXT, p_staff_name TEXT, p_device_id TEXT
) RETURNS JSONB AS $$
DECLARE
    v_op TEXT := lower(p_operator);
    v_wallet_id TEXT := public.recharge_acc_wallet_id(p_operator);
    v_is_adj BOOLEAN := p_category IN ('manualCorrection', 'otherAdjustment');
    v_entry_type TEXT;
    v_prev public.recharge_period_snapshots;
    v_pid TEXT;
    v_morning public.recharge_period_snapshots;
    v_classified BIGINT;
    v_wallet RECORD;
    v_dist RECORD;
    v_before BIGINT;
    v_after BIGINT;
    v_abs BIGINT := abs(p_amount_paise);
    v_now TIMESTAMPTZ := clock_timestamp();
    v_log_id TEXT := 'ACC_' || p_idempotency_key;
BEGIN
    IF p_category NOT IN ('topUpOwn', 'topUpDistributorCredit', 'excess', 'refund', 'bonus',
                          'commissionCredit', 'manualCorrection', 'otherAdjustment') THEN
        RAISE EXCEPTION 'INVALID_CATEGORY: %', p_category;
    END IF;
    PERFORM public.recharge_acc_validate(v_op, p_amount_paise, p_idempotency_key, v_is_adj, false);
    IF COALESCE(trim(p_reason), '') = '' THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;
    IF p_transaction_date IS NULL OR p_transaction_date > v_now + interval '5 minutes' THEN
        RAISE EXCEPTION 'FUTURE_DATE: date cannot be in the future';
    END IF;
    IF p_category = 'topUpDistributorCredit' AND COALESCE(p_distributor_id, '') = '' THEN
        RAISE EXCEPTION 'DISTRIBUTOR_REQUIRED';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtext('recharge_acc:' || p_shop_id || ':' || v_op));

    IF EXISTS (SELECT 1 FROM public.recharge_wallet_logs WHERE shop_id = p_shop_id AND idempotency_key = p_idempotency_key) THEN
        RETURN jsonb_build_object('success', true, 'replayed', true, 'reference_id', v_log_id);
    END IF;

    v_prev := public.recharge_acc_last_closing(p_shop_id, v_op);
    IF v_prev.snapshot_id IS NOT NULL AND p_transaction_date <= v_prev.created_at AND NOT v_is_adj THEN
        RAISE EXCEPTION 'LOCKED_PERIOD: that period is locked; use a correction adjustment';
    END IF;
    v_pid := public.recharge_acc_period_id(v_op, v_prev.created_at);

    SELECT * INTO v_morning FROM public.recharge_period_snapshots
    WHERE shop_id = p_shop_id AND operator = v_op AND period_id = v_pid AND kind = 'morning';
    IF FOUND AND NOT v_is_adj THEN
        SELECT COALESCE(SUM(amount_paise * adjustment_sign), 0) INTO v_classified
        FROM public.recharge_wallet_logs
        WHERE shop_id = p_shop_id AND period_id = v_pid AND category IS NOT NULL AND wallet_id = v_wallet_id;
        -- Owner corrections of the morning balance shift the unexplained amount.
        v_morning.unexplained_paise := v_morning.unexplained_paise
            + public.recharge_acc_effective_actual(p_shop_id, v_morning.snapshot_id, v_morning.actual_paise)
            - v_morning.actual_paise;
        IF p_amount_paise > v_morning.unexplained_paise - v_classified THEN
            RAISE EXCEPTION 'EXCEEDS_UNEXPLAINED: remaining unexplained is % paise', v_morning.unexplained_paise - v_classified;
        END IF;
    END IF;

    SELECT * INTO v_wallet FROM public.recharge_wallets
    WHERE shop_id = p_shop_id AND wallet_id = v_wallet_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Wallet % not found', v_wallet_id; END IF;
    v_before := v_wallet.total_balance_paise;

    v_entry_type := CASE p_category
        WHEN 'topUpOwn' THEN 'topup'
        WHEN 'topUpDistributorCredit' THEN 'distributor_credit'
        WHEN 'refund' THEN 'refund'
        WHEN 'bonus' THEN 'credit'
        WHEN 'commissionCredit' THEN 'credit'
        ELSE 'adjustment' END; -- excess: +adjustment, category 'excess'

    IF p_category = 'topUpDistributorCredit' THEN
        SELECT * INTO v_dist FROM public.recharge_distributors
        WHERE shop_id = p_shop_id AND distributor_id = p_distributor_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'UNKNOWN_DISTRIBUTOR: %', p_distributor_id; END IF;
        UPDATE public.recharge_wallets
        SET distributor_credit_balance_paise = distributor_credit_balance_paise + v_abs, last_updated_at = v_now
        WHERE shop_id = p_shop_id AND wallet_id = v_wallet_id;
    ELSIF p_amount_paise >= 0 THEN
        UPDATE public.recharge_wallets
        SET own_prepaid_balance_paise = own_prepaid_balance_paise + v_abs, last_updated_at = v_now
        WHERE shop_id = p_shop_id AND wallet_id = v_wallet_id;
    ELSE
        IF v_wallet.own_prepaid_balance_paise < v_abs THEN
            RAISE EXCEPTION 'INSUFFICIENT_BALANCE: own balance % is less than correction %', v_wallet.own_prepaid_balance_paise, v_abs;
        END IF;
        UPDATE public.recharge_wallets
        SET own_prepaid_balance_paise = own_prepaid_balance_paise - v_abs, last_updated_at = v_now
        WHERE shop_id = p_shop_id AND wallet_id = v_wallet_id;
    END IF;
    v_after := v_before + p_amount_paise;

    INSERT INTO public.recharge_wallet_logs (
        shop_id, log_id, wallet_id, entry_type, amount_paise, balance_before_paise, balance_after_paise,
        description, staff_id, staff_name, created_at, device_id,
        adjustment_sign, category, period_id, idempotency_key, reason, distributor_id, business_date
    ) VALUES (
        p_shop_id, v_log_id, v_wallet_id, v_entry_type, v_abs, v_before, v_after,
        'Classified: ' || p_category, p_staff_id, p_staff_name, v_now, COALESCE(p_device_id, 'DEV_UNSPECIFIED'),
        CASE WHEN p_amount_paise < 0 THEN -1 ELSE 1 END, p_category, v_pid, p_idempotency_key, p_reason,
        p_distributor_id, public.recharge_acc_ist_date(p_transaction_date)
    );

    IF p_category = 'topUpDistributorCredit' THEN
        UPDATE public.recharge_distributors
        SET outstanding_balance_paise = outstanding_balance_paise + v_abs
        WHERE shop_id = p_shop_id AND distributor_id = p_distributor_id;
        INSERT INTO public.recharge_distributor_ledger (
            shop_id, entry_id, distributor_id, wallet_id, amount_paise, entry_type,
            balance_before_paise, balance_after_paise, payment_mode, reference_id, notes, created_at,
            operator, idempotency_key, created_by
        ) VALUES (
            p_shop_id, v_log_id, p_distributor_id, v_wallet_id, v_abs, 'credit_extended',
            v_dist.outstanding_balance_paise, v_dist.outstanding_balance_paise + v_abs, 'credit_stock',
            v_log_id, p_reason, v_now, v_op, p_idempotency_key, p_staff_id
        );
    END IF;

    INSERT INTO public.recharge_audit_logs (shop_id, audit_id, event_type, actor_uid, device_id, entity_id, payload)
    VALUES (p_shop_id, gen_random_uuid()::text, 'ACC_CLASSIFIED_POSTING', p_staff_id, p_device_id, v_log_id,
        jsonb_build_object('operator', v_op, 'category', p_category, 'amount', p_amount_paise,
            'reason', p_reason, 'distributor', p_distributor_id, 'period', v_pid,
            'transaction_date', p_transaction_date));

    RETURN jsonb_build_object('success', true, 'replayed', false, 'reference_id', v_log_id, 'periodId', v_pid);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.recharge_acc_excess(p_shop_id TEXT)
RETURNS JSONB AS $$
    SELECT jsonb_build_object('success', true, 'entries', COALESCE(jsonb_agg(x ORDER BY x->>'at'), '[]'::jsonb))
    FROM (
        SELECT jsonb_build_object(
            'operator', lower(w.operator), 'amount_paise', l.amount_paise, 'at', l.created_at,
            'source', 'morning', 'reference_id', l.log_id) AS x
        FROM public.recharge_wallet_logs l
        JOIN public.recharge_wallets w ON w.shop_id = l.shop_id AND w.wallet_id = l.wallet_id
        WHERE l.shop_id = p_shop_id AND l.category = 'excess'
        UNION ALL
        SELECT jsonb_build_object(
            'operator', s.operator, 'amount_paise', s.v, 'at', s.created_at,
            'source', 'closing', 'reference_id', s.snapshot_id)
        FROM (
            SELECT c.operator, c.created_at, c.snapshot_id,
                   c.variance_paise + public.recharge_acc_effective_actual(c.shop_id, c.snapshot_id, c.actual_paise)
                       - c.actual_paise AS v
            FROM public.recharge_period_snapshots c
            WHERE c.shop_id = p_shop_id AND c.kind = 'closing'
        ) s
        WHERE s.v > 0
    ) q;
$$ LANGUAGE sql STABLE SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.recharge_acc_settlement(p_shop_id TEXT)
RETURNS JSONB AS $$
    WITH rows AS (
        SELECT l.distributor_id,
               COALESCE(l.operator, lower(w.operator), 'unassigned') AS operator,
               CASE WHEN l.entry_type = 'credit_extended' THEN l.amount_paise ELSE 0 END AS payable,
               CASE WHEN l.entry_type = 'settlement_payment' THEN l.amount_paise ELSE 0 END AS paid,
               CASE WHEN l.entry_type = 'settlement_payment' THEN l.created_at END AS paid_at,
               0::bigint AS pending_return
        FROM public.recharge_distributor_ledger l
        LEFT JOIN public.recharge_wallets w ON w.shop_id = l.shop_id AND w.wallet_id = l.wallet_id
        WHERE l.shop_id = p_shop_id
        UNION ALL
        SELECT d.distributor_id, COALESCE(d.default_operator, 'unassigned'), d.legacy_opening_paise, 0, NULL, 0
        FROM public.recharge_distributors d
        WHERE d.shop_id = p_shop_id AND d.legacy_opening_paise <> 0
        UNION ALL
        SELECT e.distributor_id, e.operator,
               CASE WHEN e.kind = 'credit_reversal' THEN -e.amount_paise ELSE 0 END,
               0, NULL,
               CASE e.kind WHEN 'agent_adjustment' THEN e.amount_paise
                           WHEN 'agent_return' THEN -e.amount_paise ELSE 0 END
        FROM public.recharge_acc_events e
        WHERE e.shop_id = p_shop_id AND e.distributor_id IS NOT NULL
          AND e.kind IN ('credit_reversal', 'agent_adjustment', 'agent_return')
        UNION ALL
        -- Deleted (voided) distributor payments no longer count as paid.
        SELECT e.distributor_id, e.operator, 0, -e.amount_paise, NULL, 0
        FROM public.recharge_acc_events e
        WHERE e.shop_id = p_shop_id AND e.kind = 'payment_void' AND e.distributor_id IS NOT NULL
    ), acc AS (
        SELECT r.distributor_id, r.operator, SUM(r.payable) AS payable, SUM(r.paid) AS paid,
               MAX(r.paid_at) AS last_paid, SUM(r.pending_return) AS pending_return
        FROM rows r GROUP BY r.distributor_id, r.operator
    )
    SELECT jsonb_build_object('success', true, 'accounts', COALESCE(jsonb_agg(jsonb_build_object(
        'distributor_id', a.distributor_id,
        'distributor_name', d.name,
        'operator', a.operator,
        'payable_paise', a.payable,
        'paid_paise', a.paid,
        'balance_paise', a.payable - a.paid,
        'pending_return_paise', a.pending_return,
        'last_payment_at', a.last_paid) ORDER BY d.name, a.operator), '[]'::jsonb))
    FROM acc a
    JOIN public.recharge_distributors d ON d.shop_id = p_shop_id AND d.distributor_id = a.distributor_id;
$$ LANGUAGE sql STABLE SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.recharge_acc_distributor_cash(p_shop_id TEXT, p_date DATE)
RETURNS JSONB AS $$
    SELECT jsonb_build_object('success', true, 'date', p_date,
        'entries', COALESCE(jsonb_agg(x ORDER BY x->>'at'), '[]'::jsonb))
    FROM (
        SELECT jsonb_build_object(
            'kind', 'payment',
            'distributor_id', l.distributor_id,
            'operator', COALESCE(l.operator, ''),
            'cash_paise', -COALESCE(l.actual_payment_paise, l.amount_paise),
            'at', l.created_at,
            'reference_id', l.entry_id) AS x
        FROM public.recharge_distributor_ledger l
        WHERE l.shop_id = p_shop_id
          AND l.entry_type = 'settlement_payment'
          AND l.payment_mode = 'cash'
          AND COALESCE(l.payment_date, public.recharge_acc_ist_date(l.created_at)) = p_date
          AND COALESCE(l.actual_payment_paise, l.amount_paise) > 0
          AND NOT EXISTS (SELECT 1 FROM public.recharge_acc_events v
                          WHERE v.shop_id = l.shop_id AND v.kind = 'payment_void' AND v.txn_key = l.entry_id)
        UNION ALL
        SELECT jsonb_build_object(
            'kind', 'agent_return',
            'distributor_id', e.distributor_id,
            'operator', e.operator,
            'cash_paise', e.cash_bank_paise,
            'at', e.created_at,
            'reference_id', e.event_id)
        FROM public.recharge_acc_events e
        WHERE e.shop_id = p_shop_id AND e.kind = 'agent_return'
          AND e.payment_mode = 'cash' AND e.business_date = p_date
    ) q;
$$ LANGUAGE sql STABLE SECURITY DEFINER;

-- 5. Correct the current period's morning balance.
CREATE OR REPLACE FUNCTION public.recharge_acc_correct_morning(
    p_shop_id TEXT, p_operator TEXT, p_new_paise BIGINT, p_reason TEXT,
    p_idempotency_key TEXT, p_staff_id TEXT, p_device_id TEXT
) RETURNS JSONB AS $$
DECLARE
    v_op TEXT := lower(p_operator);
    v_prev public.recharge_period_snapshots;
    v_pid TEXT;
    v_morning public.recharge_period_snapshots;
    v_old BIGINT;
    v_unexplained BIGINT;
    v_event_id TEXT := 'MCORR_' || p_idempotency_key;
    v_now TIMESTAMPTZ := clock_timestamp();
BEGIN
    PERFORM public.recharge_acc_validate(v_op, p_new_paise, p_idempotency_key, false, true);
    PERFORM public.recharge_acc_require_key_reason(p_idempotency_key, p_reason, true);
    PERFORM pg_advisory_xact_lock(hashtext('recharge_acc:' || p_shop_id || ':' || v_op));

    IF EXISTS (SELECT 1 FROM public.recharge_acc_events WHERE shop_id = p_shop_id AND idempotency_key = p_idempotency_key) THEN
        RETURN jsonb_build_object('success', true, 'replayed', true, 'reference_id', v_event_id);
    END IF;

    v_prev := public.recharge_acc_last_closing(p_shop_id, v_op);
    v_pid := public.recharge_acc_period_id(v_op, v_prev.created_at);
    SELECT * INTO v_morning FROM public.recharge_period_snapshots
    WHERE shop_id = p_shop_id AND operator = v_op AND period_id = v_pid AND kind = 'morning';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'NO_MORNING: no morning balance in the current period';
    END IF;
    v_old := public.recharge_acc_effective_actual(p_shop_id, v_morning.snapshot_id, v_morning.actual_paise);
    IF v_old = p_new_paise THEN
        RAISE EXCEPTION 'NOTHING_TO_CHANGE';
    END IF;
    v_unexplained := v_morning.unexplained_paise + (p_new_paise - v_morning.actual_paise);

    INSERT INTO public.recharge_acc_events (
        shop_id, event_id, kind, operator, txn_key, amount_paise, reason,
        business_date, idempotency_key, created_by, device_id, payload
    ) VALUES (
        p_shop_id, v_event_id, 'morning_correction', v_op, v_morning.snapshot_id, p_new_paise, trim(p_reason),
        public.recharge_acc_ist_date(v_now), p_idempotency_key, p_staff_id, p_device_id,
        jsonb_build_object('period_id', v_pid, 'old_paise', v_old, 'new_paise', p_new_paise,
            'unexplained_paise', v_unexplained)
    );

    INSERT INTO public.recharge_audit_logs (shop_id, audit_id, event_type, actor_uid, device_id, entity_id, payload)
    VALUES (p_shop_id, gen_random_uuid()::text, 'ACC_MORNING_CORRECTION', p_staff_id, p_device_id, v_morning.snapshot_id,
        jsonb_build_object('operator', v_op, 'old', v_old, 'new', p_new_paise, 'reason', p_reason));

    RETURN jsonb_build_object('success', true, 'replayed', false, 'reference_id', v_event_id,
        'oldPaise', v_old, 'newPaise', p_new_paise, 'unexplainedPaise', v_unexplained);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 6. Correct the last verified closing / reference balance, only while the
--    period after it has no morning balance yet.
CREATE OR REPLACE FUNCTION public.recharge_acc_correct_closing(
    p_shop_id TEXT, p_operator TEXT, p_new_paise BIGINT, p_reason TEXT,
    p_idempotency_key TEXT, p_staff_id TEXT, p_device_id TEXT
) RETURNS JSONB AS $$
DECLARE
    v_op TEXT := lower(p_operator);
    v_prev public.recharge_period_snapshots;
    v_event_id TEXT := 'CCORR_' || p_idempotency_key;
    v_now TIMESTAMPTZ := clock_timestamp();
BEGIN
    PERFORM public.recharge_acc_validate(v_op, p_new_paise, p_idempotency_key, false, true);
    PERFORM public.recharge_acc_require_key_reason(p_idempotency_key, p_reason, true);
    PERFORM pg_advisory_xact_lock(hashtext('recharge_acc:' || p_shop_id || ':' || v_op));

    IF EXISTS (SELECT 1 FROM public.recharge_acc_events WHERE shop_id = p_shop_id AND idempotency_key = p_idempotency_key) THEN
        RETURN jsonb_build_object('success', true, 'replayed', true, 'reference_id', v_event_id);
    END IF;

    v_prev := public.recharge_acc_last_closing(p_shop_id, v_op); -- already corrected
    IF v_prev.snapshot_id IS NULL THEN
        RAISE EXCEPTION 'PREVIOUS_CLOSING_MISSING: no verified closing to correct';
    END IF;
    IF EXISTS (SELECT 1 FROM public.recharge_period_snapshots
               WHERE shop_id = p_shop_id AND operator = v_op AND kind = 'morning'
                 AND period_id = public.recharge_acc_period_id(v_op, v_prev.created_at)) THEN
        RAISE EXCEPTION 'LOCKED_PERIOD: the next morning balance is already entered';
    END IF;
    IF v_prev.actual_paise = p_new_paise THEN
        RAISE EXCEPTION 'NOTHING_TO_CHANGE';
    END IF;

    INSERT INTO public.recharge_acc_events (
        shop_id, event_id, kind, operator, txn_key, amount_paise, reason,
        business_date, idempotency_key, created_by, device_id, payload
    ) VALUES (
        p_shop_id, v_event_id, 'closing_correction', v_op, v_prev.snapshot_id, p_new_paise, trim(p_reason),
        public.recharge_acc_ist_date(v_now), p_idempotency_key, p_staff_id, p_device_id,
        jsonb_build_object('period_id', v_prev.period_id, 'kind', v_prev.kind,
            'old_paise', v_prev.actual_paise, 'new_paise', p_new_paise,
            'variance_paise', v_prev.variance_paise + (p_new_paise - v_prev.actual_paise))
    );

    INSERT INTO public.recharge_audit_logs (shop_id, audit_id, event_type, actor_uid, device_id, entity_id, payload)
    VALUES (p_shop_id, gen_random_uuid()::text, 'ACC_CLOSING_CORRECTION', p_staff_id, p_device_id, v_prev.snapshot_id,
        jsonb_build_object('operator', v_op, 'old', v_prev.actual_paise, 'new', p_new_paise, 'reason', p_reason));

    RETURN jsonb_build_object('success', true, 'replayed', false, 'reference_id', v_event_id,
        'oldPaise', v_prev.actual_paise, 'newPaise', p_new_paise);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 7. Delete (void) a plain distributor payment.
CREATE OR REPLACE FUNCTION public.recharge_acc_void_payment(
    p_shop_id TEXT, p_entry_id TEXT, p_reason TEXT,
    p_idempotency_key TEXT, p_staff_id TEXT, p_device_id TEXT
) RETURNS JSONB AS $$
DECLARE
    v_l RECORD;
    v_op TEXT;
    v_event_id TEXT := 'PVOID_' || p_idempotency_key;
    v_now TIMESTAMPTZ := clock_timestamp();
BEGIN
    PERFORM public.recharge_acc_require_key_reason(p_idempotency_key, p_reason, true);

    SELECT l.*, lower(w.operator) AS wallet_op INTO v_l
    FROM public.recharge_distributor_ledger l
    LEFT JOIN public.recharge_wallets w ON w.shop_id = l.shop_id AND w.wallet_id = l.wallet_id
    WHERE l.shop_id = p_shop_id AND l.entry_id = p_entry_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'UNKNOWN_ENTRY: %', p_entry_id; END IF;
    v_op := COALESCE(v_l.operator, v_l.wallet_op);

    PERFORM 1 FROM public.recharge_distributors
    WHERE shop_id = p_shop_id AND distributor_id = v_l.distributor_id FOR UPDATE;

    IF EXISTS (SELECT 1 FROM public.recharge_acc_events WHERE shop_id = p_shop_id AND idempotency_key = p_idempotency_key) THEN
        RETURN jsonb_build_object('success', true, 'replayed', true, 'reference_id', v_event_id);
    END IF;
    IF v_l.entry_type <> 'settlement_payment' OR v_l.actual_payment_paise IS NOT NULL THEN
        RAISE EXCEPTION 'NOT_A_PAYMENT: only a plain distributor payment can be deleted';
    END IF;
    IF v_op IS NULL OR v_op NOT IN ('airtel', 'jio', 'vi', 'bsnl') THEN
        RAISE EXCEPTION 'INVALID_OPERATOR';
    END IF;
    IF EXISTS (SELECT 1 FROM public.recharge_acc_events
               WHERE shop_id = p_shop_id AND kind = 'payment_void' AND txn_key = p_entry_id) THEN
        RAISE EXCEPTION 'ALREADY_VOIDED: %', p_entry_id;
    END IF;

    INSERT INTO public.recharge_acc_events (
        shop_id, event_id, kind, distributor_id, operator, txn_key, amount_paise, cash_bank_paise,
        payment_mode, reason, reference_no, business_date, idempotency_key, created_by, device_id, payload
    ) VALUES (
        p_shop_id, v_event_id, 'payment_void', v_l.distributor_id, v_op, p_entry_id, v_l.amount_paise, 0,
        v_l.payment_mode, trim(p_reason), v_l.reference_no, public.recharge_acc_ist_date(v_now),
        p_idempotency_key, p_staff_id, p_device_id,
        jsonb_build_object('payment_date', v_l.payment_date, 'paid_at', v_l.created_at, 'notes', v_l.notes)
    );

    -- Legacy single-balance column: the payment had reduced it.
    UPDATE public.recharge_distributors
    SET outstanding_balance_paise = outstanding_balance_paise + v_l.amount_paise
    WHERE shop_id = p_shop_id AND distributor_id = v_l.distributor_id;

    INSERT INTO public.recharge_audit_logs (shop_id, audit_id, event_type, actor_uid, device_id, entity_id, payload)
    VALUES (p_shop_id, gen_random_uuid()::text, 'ACC_PAYMENT_VOID', p_staff_id, p_device_id, p_entry_id,
        jsonb_build_object('distributor', v_l.distributor_id, 'operator', v_op, 'amount', v_l.amount_paise,
            'mode', v_l.payment_mode, 'reason', p_reason));

    RETURN jsonb_build_object('success', true, 'replayed', false, 'reference_id', v_event_id,
        'amountPaise', v_l.amount_paise);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 8. Read: ledger rows of one distributor (x operator), newest first.
CREATE OR REPLACE FUNCTION public.recharge_acc_distributor_entries(
    p_shop_id TEXT, p_distributor_id TEXT, p_operator TEXT
) RETURNS JSONB AS $$
    SELECT jsonb_build_object('success', true, 'entries', COALESCE(jsonb_agg(x ORDER BY x->>'at' DESC), '[]'::jsonb))
    FROM (
        SELECT jsonb_build_object(
            'entry_id', l.entry_id,
            'type', l.entry_type,
            'operator', COALESCE(l.operator, lower(w.operator)),
            'amount_paise', l.amount_paise,
            'payment_mode', l.payment_mode,
            'reference_no', COALESCE(l.reference_no, ''),
            'notes', COALESCE(l.notes, ''),
            'at', l.created_at,
            'agent_settlement', l.actual_payment_paise IS NOT NULL,
            'voided', v.event_id IS NOT NULL,
            'void_reason', v.reason) AS x
        FROM public.recharge_distributor_ledger l
        LEFT JOIN public.recharge_wallets w ON w.shop_id = l.shop_id AND w.wallet_id = l.wallet_id
        LEFT JOIN public.recharge_acc_events v
               ON v.shop_id = l.shop_id AND v.kind = 'payment_void' AND v.txn_key = l.entry_id
        WHERE l.shop_id = p_shop_id AND l.distributor_id = p_distributor_id
          AND (p_operator IS NULL OR COALESCE(l.operator, lower(w.operator)) = lower(p_operator))
        ORDER BY l.created_at DESC
        LIMIT 100
    ) q;
$$ LANGUAGE sql STABLE SECURITY DEFINER;

-- 9. Execution rights: only the Edge Function (service role).
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN
        SELECT p.oid::regprocedure AS sig
        FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname LIKE 'recharge\_%'
    LOOP
        EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.sig);
        EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.sig);
    END LOOP;
END $$;
