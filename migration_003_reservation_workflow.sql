
-- ==========================================
-- RESERVATION WORKFLOW AUTOMATION
-- ==========================================

-- 1. Allow reservations only when all copies
-- of the requested book are currently borrowed.

CREATE OR REPLACE FUNCTION public.check_book_is_fully_loaned()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_copies_total integer;
    v_active_loans integer;
BEGIN
    SELECT copies_total
    INTO v_copies_total
    FROM public.books
    WHERE id = NEW.book_id
    FOR UPDATE;

    IF v_copies_total IS NULL THEN
        RAISE EXCEPTION 'Book not found';
    END IF;

    SELECT COUNT(*)
    INTO v_active_loans
    FROM public.loans
    WHERE book_id = NEW.book_id
      AND returned_on IS NULL;

    IF v_active_loans < v_copies_total THEN
        RAISE EXCEPTION
            'Reservation not allowed: a copy is still available';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS reservations_require_all_copies_loaned
ON public.reservations;

CREATE TRIGGER reservations_require_all_copies_loaned
BEFORE INSERT ON public.reservations
FOR EACH ROW
EXECUTE FUNCTION public.check_book_is_fully_loaned();


-- 2. Automatically fulfil the oldest pending
-- reservation when a loan is returned.

CREATE OR REPLACE FUNCTION public.fulfil_oldest_reservation_on_return()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_reservation_id uuid;
BEGIN
    IF OLD.returned_on IS NULL
       AND NEW.returned_on IS NOT NULL THEN

        SELECT id
        INTO v_reservation_id
        FROM public.reservations
        WHERE book_id = NEW.book_id
          AND status = 'pending'
        ORDER BY reserved_at ASC, id ASC
        LIMIT 1
        FOR UPDATE;

        IF v_reservation_id IS NOT NULL THEN
            UPDATE public.reservations
            SET status = 'fulfilled',
                fulfilled_at = now()
            WHERE id = v_reservation_id;
        END IF;

    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS fulfil_reservation_after_loan_return
ON public.loans;

CREATE TRIGGER fulfil_reservation_after_loan_return
AFTER UPDATE OF returned_on ON public.loans
FOR EACH ROW
EXECUTE FUNCTION public.fulfil_oldest_reservation_on_return();


-- 3. Verify both triggers exist.

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_trigger
        WHERE tgname = 'reservations_require_all_copies_loaned'
          AND NOT tgisinternal
    ) THEN
        RAISE EXCEPTION 'FAIL: Reservation eligibility trigger missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_trigger
        WHERE tgname = 'fulfil_reservation_after_loan_return'
          AND NOT tgisinternal
    ) THEN
        RAISE EXCEPTION 'FAIL: Reservation fulfilment trigger missing';
    END IF;

    RAISE NOTICE 'PASS: Both reservation workflow triggers exist';
END;
$$;
