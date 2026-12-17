-- =====================================================================
--  Blue Village Residence — estrutura do banco no Supabase
--  Cole TODO este arquivo em: Supabase > SQL Editor > New query > Run
--  Pode ser executado mais de uma vez sem problema.
--  A senha inicial do admin NÃO fica neste arquivo (veja o README, passo 3.1).
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------- Remove a estrutura da versão anterior do sistema ----------
drop table if exists public.lanc   cascade;
drop table if exists public.manut  cascade;
drop table if exists public.forn   cascade;
drop table if exists public.logs   cascade;
do $$ begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'perfis' and column_name = 'perfil') then
    drop table public.perfis cascade;
  end if;
end $$;
drop function if exists public.eh_admin() cascade;
drop function if exists public.bootstrap_admin() cascade;
drop function if exists public.admin_definir_senha(uuid, text) cascade;
drop function if exists public.admin_excluir_usuario(uuid) cascade;
drop function if exists public.admin_remover_orfao(text) cascade;
drop function if exists public.admin_zerar_banco() cascade;
drop function if exists public.admin_zerar_banco(text) cascade;
drop function if exists public.bv_travar_concluida() cascade;
drop function if exists public.bv_proteger_concluida() cascade;

-- ---------- Tabelas ----------
create table if not exists public.perfis (
  id        uuid primary key references auth.users(id) on delete cascade,
  usuario   text not null unique,
  nome      text not null,
  funcao    text not null default 'Administrativo',
  criado_em timestamptz not null default now()
);

create table if not exists public.transactions (
  id          bigint generated always as identity primary key,
  description text not null,
  category    text not null,
  type        text not null check (type in ('entrada', 'saida', 'saldo')),
  account     text not null default 'Conta Principal',
  amount      numeric(14,2) not null default 0,
  date        date not null,
  tower       text not null default 'Geral',
  created_by  text,
  created_at  timestamptz not null default now()
);

-- Conta de cada movimentação: Conta Principal, Fundo de Reserva ou Salão de Festa
alter table public.transactions add column if not exists account text not null default 'Conta Principal';

-- Tipo 'saldo' (Saldo Atual da Conta): o valor informado SUBSTITUI o saldo da conta a partir da data
alter table public.transactions drop constraint if exists transactions_type_check;
alter table public.transactions add constraint transactions_type_check check (type in ('entrada', 'saida', 'saldo'));

create table if not exists public.suppliers (
  id              bigint generated always as identity primary key,
  name            text not null,
  service         text not null,
  contact_name    text,
  contact_phone   text,
  contract_status text not null default 'Ativo',
  monthly_value   numeric(14,2) not null default 0,
  expiry_date     date,
  contract_link   text
);

create table if not exists public.maintenance (
  id         bigint generated always as identity primary key,
  tower      text not null,
  item       text not null,
  status     text not null default 'Pendente',
  priority   text not null default 'Média',
  due_date   date,
  notes      text,
  created_by text,
  created_at timestamptz not null default now()
);

-- Orçamentos: cada cotação guarda até 3 orçamentos (empresa, valor, prazo, contato, observações)
create table if not exists public.quotes (
  id               bigint generated always as identity primary key,
  titulo           text not null,
  local            text,
  categoria        text,
  data             date not null default current_date,
  descricao        text,
  orcamentos       jsonb not null default '[]'::jsonb,
  status           text not null default 'Em cotação' check (status in ('Em cotação', 'Aprovado', 'Cancelado')),
  escolhido        int,
  empresa_aprovada text,
  valor_aprovado   numeric(14,2),
  justificativa    text,
  aprovado_por     text,
  aprovado_em      timestamptz,
  created_by       text,
  created_at       timestamptz not null default now()
);

-- Estoque: cadastro de peças/materiais e o histórico de entradas, saídas e ajustes.
-- A quantidade do item só muda pelas movimentações (o banco calcula o saldo).
create table if not exists public.stock_items (
  id           bigint generated always as identity primary key,
  nome         text not null,
  codigo       text,
  categoria    text,
  unidade      text not null default 'un',
  local_guarda text,
  quantidade   numeric(14,3) not null default 0 check (quantidade >= 0),
  minimo       numeric(14,3) not null default 0 check (minimo >= 0),
  custo        numeric(14,2),
  obs          text,
  created_by   text,
  created_at   timestamptz not null default now()
);

create table if not exists public.stock_moves (
  id            bigint generated always as identity primary key,
  item_id       bigint not null references public.stock_items(id) on delete cascade,
  tipo          text not null check (tipo in ('Entrada', 'Saída', 'Ajuste')),
  quantidade    numeric(14,3) not null check (quantidade >= 0),
  saldo_antes   numeric(14,3),
  saldo_apos    numeric(14,3),
  data          date not null default current_date,
  setor         text,
  manutencao_id bigint,
  fornecedor    text,
  documento     text,
  custo         numeric(14,2),
  obs           text,
  usuario       text,
  created_at    timestamptz not null default now()
);

create index if not exists stock_moves_item on public.stock_moves (item_id, id desc);

-- Inventário: equipamentos e móveis do condomínio (cadeiras, mesas...), cada um com nº de patrimônio e setor.
create table if not exists public.inventario (
  id          bigint generated always as identity primary key,
  patrimonio  text not null,
  nome        text not null,
  setor       text not null,
  obs         text,
  created_by  text,
  created_at  timestamptz not null default now()
);
-- o nº de patrimônio não se repete (não diferencia maiúsculas nem espaços nas pontas)
create unique index if not exists inventario_patrimonio on public.inventario (lower(btrim(patrimonio)));

-- Regimento Interno e Convenção: um arquivo atual de cada (o arquivo fica no Storage)
create table if not exists public.documentos (
  tipo         text primary key check (tipo in ('regimento', 'convencao')),
  caminho      text not null,
  nome         text not null,
  tamanho      bigint,
  tipo_arquivo text,
  enviado_por  text,
  enviado_em   timestamptz not null default now()
);

-- Contratos (vários arquivos; o arquivo fica no Storage, pasta "contratos/")
create table if not exists public.contratos (
  id           bigint generated always as identity primary key,
  empresa      text,
  titulo       text,
  vencimento   date,
  caminho      text not null,
  nome         text not null,
  tamanho      bigint,
  tipo_arquivo text,
  obs          text,
  enviado_por  text,
  enviado_em   timestamptz not null default now()
);
-- contratos agora são só arquivos (empresa deixou de ser obrigatória)
alter table public.contratos alter column empresa drop not null;

create table if not exists public.audit_logs (
  id        bigint generated always as identity primary key,
  action    text not null,
  details   text,
  timestamp timestamptz not null default now()
);
create index if not exists audit_logs_ts_idx on public.audit_logs (timestamp desc);

-- Parâmetros do sistema (salário mínimo usado no teto de gastos: 5x por mês)
create table if not exists public.config (
  id      text primary key default 'main',
  salario numeric(14,2) not null default 1518
);
-- Se existir a tabela config da versão antiga (sem a coluna salario), ela é recriada
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema='public' and table_name='config' and column_name='salario') then
    drop table public.config cascade;
    create table public.config (id text primary key default 'main', salario numeric(14,2) not null default 1518);
  end if;
end $$;
insert into public.config (id) values ('main') on conflict (id) do nothing;

-- Senha inicial do admin: guardada só como hash, numa tabela que o site não consegue ler
create table if not exists public.bv_privado (chave text primary key, valor text not null);
alter table public.bv_privado enable row level security;
revoke all on public.bv_privado from anon, authenticated;

-- ---------- Permissão: usuário logado e cadastrado ----------
create or replace function public.eh_ativo() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis where id = auth.uid());
$$;

-- ---------- Segurança por linha (RLS) ----------
alter table public.perfis       enable row level security;
alter table public.transactions enable row level security;
alter table public.suppliers    enable row level security;
alter table public.maintenance  enable row level security;
alter table public.audit_logs   enable row level security;
alter table public.config       enable row level security;
alter table public.quotes       enable row level security;
alter table public.stock_items  enable row level security;
alter table public.stock_moves  enable row level security;
alter table public.inventario   enable row level security;

-- ---------- Permissões de perfil ----------
-- Cada função (cargo) acessa só as telas marcadas em "Permissões de Perfil".
-- O Síndico e o usuário admin sempre têm acesso total.
-- Telas (docs = menu Documentos, inventory = menu Inventário): dashboard, finance, maintenance, suppliers, quotes, docs, stock, inventory, users, database
create table if not exists public.permissoes (
  funcao         text primary key,
  telas          text[] not null default '{}',
  atualizado_por text,
  atualizado_em  timestamptz not null default now()
);
alter table public.permissoes enable row level security;

create or replace function public.bv_permissoes_padrao() returns void
language sql security definer set search_path = public as $$
  insert into public.permissoes (funcao, telas) values
    ('Subsíndico',      '{dashboard,finance,maintenance,suppliers,quotes,docs,stock,inventory,users,database}'),
    ('Conselho Fiscal', '{dashboard,finance,maintenance,suppliers,quotes,docs,stock,inventory,users,database}'),
    ('Administrativo',  '{dashboard,finance,maintenance,suppliers,quotes,docs,stock,inventory,users,database}'),
    ('Supervisor',      '{maintenance,suppliers,quotes,docs,stock,inventory}')
  on conflict (funcao) do nothing;
$$;
do $$ begin perform public.bv_permissoes_padrao(); end $$;
revoke execute on function public.bv_permissoes_padrao() from public, anon, authenticated;

-- uma única vez: quem já tinha Estoque passa a ter também o Inventário (pode ser removido em Permissões de Perfil)
do $$
begin
  if not exists (select 1 from public.bv_privado where chave = 'mig_inventory') then
    update public.permissoes set telas = array_append(telas, 'inventory') where 'stock' = any (telas) and not ('inventory' = any (telas));
    insert into public.bv_privado (chave, valor) values ('mig_inventory', '1');
  end if;
end $$;

-- uma única vez: libera a nova tela "Regimento & Convenção" para as funções já existentes
do $$
begin
  if not exists (select 1 from public.bv_privado where chave = 'mig_docs') then
    update public.permissoes set telas = array_append(telas, 'docs') where not ('docs' = any (telas));
    insert into public.bv_privado (chave, valor) values ('mig_docs', '1');
  end if;
end $$;

create or replace function public.pode(tela text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.perfis p
     where p.id = auth.uid()
       and (p.usuario = 'admin' or p.funcao = 'Síndico'
            or exists (select 1 from public.permissoes x where x.funcao = p.funcao and tela = any (x.telas))));
$$;

-- remove as regras antigas (todos acessavam tudo)
drop policy if exists ativos on public.transactions;
drop policy if exists ativos on public.suppliers;
drop policy if exists ativos on public.maintenance;
drop policy if exists ativos on public.config;
drop policy if exists ativos on public.quotes;
drop policy if exists ativos on public.stock_items;
drop policy if exists ativos on public.stock_moves;
do $$
declare t text;
begin
  foreach t in array array['transactions','suppliers','maintenance','config','quotes','stock_items','stock_moves','permissoes'] loop
    execute format('drop policy if exists ler on public.%I', t);
    execute format('drop policy if exists gravar on public.%I', t);
  end loop;
end $$;

-- ler: telas que mostram os dados | gravar: tela dona dos dados
create policy ler    on public.transactions for select to authenticated using (public.pode('finance') or public.pode('dashboard'));
create policy gravar on public.transactions for all    to authenticated using (public.pode('finance')) with check (public.pode('finance'));
create policy ler    on public.suppliers    for select to authenticated using (public.pode('suppliers') or public.pode('dashboard') or public.pode('quotes'));
create policy gravar on public.suppliers    for all    to authenticated using (public.pode('suppliers')) with check (public.pode('suppliers'));
create policy ler    on public.maintenance  for select to authenticated using (public.pode('maintenance') or public.pode('dashboard') or public.pode('stock'));
create policy gravar on public.maintenance  for all    to authenticated using (public.pode('maintenance')) with check (public.pode('maintenance'));
create policy gravar on public.quotes       for all    to authenticated using (public.pode('quotes')) with check (public.pode('quotes'));
create policy ler    on public.stock_items  for select to authenticated using (public.pode('stock') or public.pode('dashboard'));
create policy gravar on public.stock_items  for all    to authenticated using (public.pode('stock')) with check (public.pode('stock'));
create policy gravar on public.stock_moves  for all    to authenticated using (public.pode('stock')) with check (public.pode('stock'));
drop policy if exists ler on public.inventario;
drop policy if exists gravar on public.inventario;
create policy ler    on public.inventario   for select to authenticated using (public.pode('inventory'));
create policy gravar on public.inventario   for all    to authenticated using (public.pode('inventory')) with check (public.pode('inventory'));
create policy ler    on public.config       for select to authenticated using (public.eh_ativo());
create policy gravar on public.config       for all    to authenticated using (public.pode('finance')) with check (public.pode('finance'));
alter table public.documentos enable row level security;
drop policy if exists ler on public.documentos;
drop policy if exists gravar on public.documentos;
alter table public.contratos enable row level security;
drop policy if exists ler on public.contratos;
drop policy if exists gravar on public.contratos;
create policy ler    on public.contratos    for select to authenticated using (public.pode('docs'));
create policy gravar on public.contratos    for all    to authenticated using (public.pode('users')) with check (public.pode('users'));
create policy ler    on public.documentos   for select to authenticated using (public.pode('docs'));
create policy gravar on public.documentos   for all    to authenticated using (public.pode('users')) with check (public.pode('users'));
create policy ler    on public.permissoes   for select to authenticated using (public.eh_ativo());
create policy gravar on public.permissoes   for all    to authenticated using (public.pode('users')) with check (public.pode('users'));

drop policy if exists logs_ler on public.audit_logs;
drop policy if exists logs_criar on public.audit_logs;
create policy logs_ler   on public.audit_logs for select to authenticated using (public.pode('database'));
create policy logs_criar on public.audit_logs for insert to authenticated with check (public.eh_ativo());

drop policy if exists perfis_ler on public.perfis;
drop policy if exists perfis_criar on public.perfis;
drop policy if exists perfis_alterar on public.perfis;
drop policy if exists perfis_apagar on public.perfis;
create policy perfis_ler    on public.perfis for select to authenticated using (public.eh_ativo() or id = auth.uid());
create policy perfis_criar  on public.perfis for insert to authenticated with check (public.pode('users') and usuario <> 'admin');
create policy perfis_alterar on public.perfis for update to authenticated using (public.pode('users') and usuario <> 'admin' and id <> auth.uid()) with check (public.pode('users') and usuario <> 'admin');

-- ---------- Primeiro acesso do admin ----------
create or replace function public.precisa_bootstrap() returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.perfis);
$$;

create or replace function public.senha_inicial_hash() returns text
language plpgsql stable security definer set search_path = public as $$
declare h text;
begin
  select valor into h from public.bv_privado where chave = 'senha_inicial_admin';
  if h is null then raise exception 'Senha inicial não configurada'; end if;
  return h;
end $$;

create or replace function public.confere_senha_inicial(senha text) returns boolean
language plpgsql stable security definer set search_path = public, extensions as $$
declare h text;
begin
  if exists (select 1 from public.perfis) then return false; end if;
  h := public.senha_inicial_hash();
  return h = extensions.crypt(coalesce(senha, ''), h);
end $$;

drop function if exists public.bootstrap_admin(text);
create or replace function public.bootstrap_admin(senha text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if exists (select 1 from public.perfis) then raise exception 'Sistema já inicializado'; end if;
  if not public.confere_senha_inicial(senha) then raise exception 'Não autorizado'; end if;
  if auth.uid() is null or (select email from auth.users where id = auth.uid()) <> 'admin@bluevillage.app' then
    raise exception 'Não autorizado';
  end if;
  insert into public.perfis (id, usuario, nome, funcao) values (auth.uid(), 'admin', 'Anthony Melo', 'Síndico');
end $$;

-- ---------- Usuários ----------
-- Exclui um usuário (login + perfil). O "admin" e o próprio usuário não podem ser excluídos.
create or replace function public.excluir_usuario(alvo uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.pode('users') then raise exception 'Não autorizado'; end if;
  if alvo = auth.uid() then raise exception 'Não é possível excluir o próprio usuário'; end if;
  if exists (select 1 from public.perfis where id = alvo and usuario = 'admin') then
    raise exception 'O usuário principal não pode ser excluído';
  end if;
  delete from auth.users where id = alvo;
end $$;

-- Remove um login que ficou sem perfil (ex.: cadastro interrompido)
create or replace function public.remover_login_orfao(email_alvo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.pode('users') then raise exception 'Não autorizado'; end if;
  delete from auth.users u where u.email = lower(email_alvo)
    and not exists (select 1 from public.perfis p where p.id = u.id);
end $$;

-- Zerar o sistema: exige a senha do usuário "admin" (conferida aqui no banco).
-- Apaga todos os dados e usuários; só o "admin" permanece, com a senha inicial.
create or replace function public.zerar_sistema(senha text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  if not public.pode('database') then raise exception 'Não autorizado'; end if;
  select encrypted_password into h from auth.users where email = 'admin@bluevillage.app';
  if h is null or h <> extensions.crypt(coalesce(senha, ''), h) then raise exception 'Senha incorreta'; end if;
  truncate table public.transactions, public.suppliers, public.maintenance, public.quotes, public.stock_moves, public.stock_items, public.inventario, public.audit_logs restart identity;
  delete from auth.users where email <> 'admin@bluevillage.app' and email like '%@bluevillage.app';
  delete from public.permissoes where true;
  perform public.bv_permissoes_padrao();
  -- encerra as sessões abertas (os aparelhos voltam para a tela de login)
  delete from auth.sessions where true;
  update auth.users set encrypted_password = public.senha_inicial_hash(), updated_at = now()
    where email = 'admin@bluevillage.app';
  update public.perfis set nome = 'Anthony Melo', funcao = 'Síndico' where usuario = 'admin';
  insert into public.audit_logs (action, details) values ('ZERAR_SISTEMA', 'Sistema zerado pelo administrador.');
end $$;
revoke execute on function public.zerar_sistema(text)          from public, anon;
grant  execute on function public.zerar_sistema(text)          to authenticated;

-- Restaurar backup: substitui os dados pelos do arquivo .json (exige a senha do admin, conferida aqui no banco).
-- Só mexe nas tabelas que estão no arquivo. Não restaura usuários de login (perfis) nem a senha.
-- Tudo acontece numa única transação: se algo der errado, nada muda.
create or replace function public.restaurar_backup(senha text, dados jsonb) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare h text; t text; restauradas text[] := '{}'; seq text;
  apagar  text[] := array['stock_moves','stock_items','quotes','maintenance','suppliers','transactions','inventario','documentos','contratos','permissoes','audit_logs','config'];
  inserir text[] := array['config','permissoes','suppliers','maintenance','quotes','transactions','inventario','documentos','contratos','stock_items','stock_moves','audit_logs'];
  com_id  text[] := array['transactions','suppliers','maintenance','quotes','stock_items','stock_moves','inventario','contratos','audit_logs'];
begin
  if not public.pode('database') then raise exception 'Não autorizado'; end if;
  select encrypted_password into h from auth.users where email = 'admin@bluevillage.app';
  if h is null or h <> extensions.crypt(coalesce(senha, ''), h) then raise exception 'Senha incorreta'; end if;
  if jsonb_typeof(dados) is distinct from 'object' or jsonb_typeof(dados->'tabelas') is distinct from 'object' then
    raise exception 'Arquivo inválido: não é um backup do Blue Village.';
  end if;
  -- confere o formato antes de apagar qualquer coisa
  foreach t in array inserir loop
    if (dados->'tabelas') ? t then
      if jsonb_typeof(dados->'tabelas'->t) is distinct from 'array' then raise exception 'Backup inválido na tabela %', t; end if;
      restauradas := restauradas || t;
    end if;
  end loop;
  -- desliga as regras de negócio (ex.: estoque) só durante a restauração: os saldos já vêm gravados no arquivo
  foreach t in array restauradas loop execute format('alter table public.%I disable trigger user', t); end loop;
  foreach t in array apagar loop
    if t = any(restauradas) then execute format('delete from public.%I', t); end if;
  end loop;
  foreach t in array inserir loop
    if t = any(restauradas) then
      execute format('insert into public.%I overriding system value select * from jsonb_populate_recordset(null::public.%I, $1)', t, t) using dados->'tabelas'->t;
    end if;
  end loop;
  -- a numeração continua depois do último registro restaurado
  foreach t in array com_id loop
    if t = any(restauradas) then
      seq := pg_get_serial_sequence('public.' || t, 'id');
      if seq is not null then execute format('select setval(%L, coalesce((select max(id) from public.%I), 0) + 1, false)', seq, t); end if;
    end if;
  end loop;
  foreach t in array restauradas loop execute format('alter table public.%I enable trigger user', t); end loop;
  insert into public.audit_logs (action, details) values ('RESTAURAR_BACKUP',
    format('Backup restaurado pelo administrador (arquivo exportado em %s por %s).', coalesce(dados->>'exportadoEm', '-'), coalesce(dados->>'exportadoPor', '-')));
  return array_to_string(restauradas, ', ');
end $$;
revoke execute on function public.restaurar_backup(text, jsonb) from public, anon;
grant  execute on function public.restaurar_backup(text, jsonb) to authenticated;

revoke execute on function public.senha_inicial_hash()          from public, anon, authenticated;
revoke execute on function public.bootstrap_admin(text)         from public, anon;
revoke execute on function public.excluir_usuario(uuid)         from public, anon;
revoke execute on function public.remover_login_orfao(text)     from public, anon;
grant  execute on function public.precisa_bootstrap()           to anon, authenticated;
grant  execute on function public.confere_senha_inicial(text)   to anon, authenticated;
grant  execute on function public.bootstrap_admin(text)         to authenticated;
grant  execute on function public.excluir_usuario(uuid)         to authenticated;
grant  execute on function public.remover_login_orfao(text)     to authenticated;

-- ---------- Chamado de manutenção concluído fica travado ----------
-- Não pode ser editado nem excluído. (O "Zerar sistema" usa TRUNCATE, que não passa por esta trava.)
create or replace function public.bv_travar_concluido() returns trigger
language plpgsql as $$
begin
  if old.status = 'Concluído' then
    if tg_op = 'DELETE' then raise exception 'Chamado concluído não pode ser excluído'; end if;
    raise exception 'Chamado concluído não pode ser editado';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
drop trigger if exists bv_travar_concluido on public.maintenance;
create trigger bv_travar_concluido before update or delete on public.maintenance
  for each row execute function public.bv_travar_concluido();

-- ---------- Cotação aprovada ou cancelada fica travada ----------
create or replace function public.bv_travar_cotacao() returns trigger
language plpgsql as $$
begin
  if old.status in ('Aprovado', 'Cancelado') then
    raise exception 'Cotação % não pode ser alterada nem excluída', case when old.status = 'Aprovado' then 'aprovada' else 'cancelada' end;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  if new.status = 'Aprovado' and jsonb_array_length(coalesce(new.orcamentos, '[]'::jsonb)) < 3 then
    raise exception 'São necessários 3 orçamentos para aprovar';
  end if;
  return new;
end $$;
drop trigger if exists bv_travar_cotacao on public.quotes;
create trigger bv_travar_cotacao before update or delete on public.quotes
  for each row execute function public.bv_travar_cotacao();

-- ---------- Arquivos do Regimento e da Convenção (Supabase Storage) ----------
-- Pasta privada "documentos": baixar = quem tem a tela; enviar/substituir = quem tem Gestão de Usuários.
insert into storage.buckets (id, name, public, file_size_limit)
values ('documentos', 'documentos', false, 52428800)
on conflict (id) do nothing;
drop policy if exists bv_docs_ler on storage.objects;
drop policy if exists bv_docs_enviar on storage.objects;
drop policy if exists bv_docs_alterar on storage.objects;
drop policy if exists bv_docs_apagar on storage.objects;
create policy bv_docs_ler     on storage.objects for select to authenticated using (bucket_id = 'documentos' and public.pode('docs'));
create policy bv_docs_enviar  on storage.objects for insert to authenticated with check (bucket_id = 'documentos' and public.pode('users'));
create policy bv_docs_alterar on storage.objects for update to authenticated using (bucket_id = 'documentos' and public.pode('users'));
create policy bv_docs_apagar  on storage.objects for delete to authenticated using (bucket_id = 'documentos' and public.pode('users'));

-- Orçamentos enviados pelos fornecedores (pasta "orcamentos" dentro do bucket documentos).
-- Enviar, baixar e apagar: quem tem a tela Orçamentos (quotes).
drop policy if exists bv_orc_ler     on storage.objects;
drop policy if exists bv_orc_enviar  on storage.objects;
drop policy if exists bv_orc_apagar  on storage.objects;
create policy bv_orc_ler     on storage.objects for select to authenticated using (bucket_id = 'documentos' and name like 'orcamentos/%' and public.pode('quotes'));
create policy bv_orc_enviar  on storage.objects for insert to authenticated with check (bucket_id = 'documentos' and name like 'orcamentos/%' and public.pode('quotes'));
create policy bv_orc_apagar  on storage.objects for delete to authenticated using (bucket_id = 'documentos' and name like 'orcamentos/%' and public.pode('quotes'));

-- ---------- Estoque: saldo calculado pelo banco ----------
-- Cada entrada soma, cada saída subtrai (sem deixar ficar negativo) e o ajuste
-- de inventário troca o saldo pela quantidade contada.
create or replace function public.bv_movimentar_estoque() returns trigger
language plpgsql as $$
declare atual numeric; novo numeric;
begin
  select quantidade into atual from public.stock_items where id = new.item_id for update;
  if not found then raise exception 'Item de estoque não encontrado'; end if;
  if new.tipo <> 'Ajuste' and coalesce(new.quantidade, 0) <= 0 then raise exception 'Informe uma quantidade maior que zero'; end if;
  novo := case new.tipo when 'Entrada' then atual + new.quantidade
                        when 'Saída'   then atual - new.quantidade
                        else new.quantidade end;
  if novo < 0 then raise exception 'Estoque insuficiente: há apenas % disponível', trim_scale(atual); end if;
  new.saldo_antes := atual;
  new.saldo_apos  := novo;
  perform set_config('bv.estoque', '1', true);
  update public.stock_items
     set quantidade = novo,
         custo = case when new.tipo = 'Entrada' and new.custo is not null then new.custo else custo end
   where id = new.item_id;
  perform set_config('bv.estoque', '0', true);
  return new;
end $$;
drop trigger if exists bv_movimentar_estoque on public.stock_moves;
create trigger bv_movimentar_estoque before insert on public.stock_moves
  for each row execute function public.bv_movimentar_estoque();

-- O histórico não pode ser alterado nem apagado (só some junto com o item excluído)
create or replace function public.bv_travar_movimento() returns trigger
language plpgsql as $$
begin
  if tg_op = 'DELETE' and pg_trigger_depth() > 1 then return old; end if;
  raise exception 'O histórico do estoque não pode ser alterado. Para corrigir, faça um ajuste de inventário.';
end $$;
drop trigger if exists bv_travar_movimento on public.stock_moves;
create trigger bv_travar_movimento before update or delete on public.stock_moves
  for each row execute function public.bv_travar_movimento();

-- A quantidade do item só muda por movimentação; item com saldo não pode ser excluído
create or replace function public.bv_travar_item_estoque() returns trigger
language plpgsql as $$
begin
  if tg_op = 'INSERT' then new.quantidade := 0; return new; end if;
  if tg_op = 'DELETE' then
    if old.quantidade > 0 then raise exception 'Item com saldo não pode ser excluído. Faça antes um ajuste de inventário para zero.'; end if;
    return old;
  end if;
  if new.quantidade is distinct from old.quantidade and coalesce(current_setting('bv.estoque', true), '0') <> '1' then
    raise exception 'A quantidade só muda por entrada, saída ou ajuste de inventário';
  end if;
  return new;
end $$;
drop trigger if exists bv_travar_item_estoque on public.stock_items;
create trigger bv_travar_item_estoque before insert or update or delete on public.stock_items
  for each row execute function public.bv_travar_item_estoque();

-- ---------- Confirmação automática dos logins internos ----------
create or replace function public.bv_autoconfirmar() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email like '%@bluevillage.app' and new.email_confirmed_at is null then
    new.email_confirmed_at := now();
  end if;
  return new;
end $$;
drop trigger if exists bv_autoconfirmar on auth.users;
create trigger bv_autoconfirmar before insert on auth.users
  for each row execute function public.bv_autoconfirmar();

-- ---------- Tempo real (atualização automática entre aparelhos) ----------
do $$
declare t text;
begin
  foreach t in array array['perfis','transactions','suppliers','maintenance','audit_logs','config','quotes','stock_items','stock_moves','inventario','permissoes','documentos','contratos'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
