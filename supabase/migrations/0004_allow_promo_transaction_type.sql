-- Allow promo redemptions in the demo wallet transaction ledger.
-- Existing rows and other transaction types are preserved.
alter table public.transactions
  drop constraint if exists transactions_type_check;

alter table public.transactions
  add constraint transactions_type_check
  check (type in ('demo_credit','promo','stake','payout','withdrawal','refund','adjustment'));
