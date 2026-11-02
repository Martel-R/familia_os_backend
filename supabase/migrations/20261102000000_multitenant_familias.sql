-- ====================================================================================
-- MIGRAÇÃO MULTI-TENANT: ISOLAMENTO POR FAMÍLIA (TENANT) NO SCHEMA familialm
-- Compartilhando a mesma instância Supabase do Bluetech Signage TV (api-supabase.martel.page)
-- ====================================================================================

CREATE SCHEMA IF NOT EXISTS familialm;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- 1. Tabela de Tenants (Famílias / Casas)
CREATE TABLE IF NOT EXISTS familialm.familias (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nome VARCHAR(255) NOT NULL,
    slug VARCHAR(100),
    codigo_convite VARCHAR(30) UNIQUE DEFAULT UPPER(SUBSTRING(MD5(RANDOM()::TEXT) FROM 1 FOR 8)),
    plano VARCHAR(50) DEFAULT 'familiar', -- 'gratuito', 'familiar', 'premium'
    ativo BOOLEAN DEFAULT TRUE,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Garantir família padrão para os dados existentes (Família Martel)
INSERT INTO familialm.familias (id, nome, slug, codigo_convite, plano, ativo)
VALUES (
    '00000000-0000-0000-0000-000000000001',
    'Família Martel',
    'familia-martel',
    'MARTEL',
    'premium',
    TRUE
)
ON CONFLICT (id) DO NOTHING;

-- 2. Adicionar coluna familia_id em todas as tabelas do schema familialm
DO $$
DECLARE
    tbl TEXT;
    tabelas TEXT[] := ARRAY[
        'usuarios',
        'contas_bancarias',
        'categorias_financeiras',
        'cofrinhos',
        'cofrinhos_aportes',
        'despesas_recorrentes',
        'transacoes_financeiras',
        'integracoes_google',
        'eventos',
        'convidados',
        'eventos_tarefas',
        'cotacoes',
        'cofre_credenciais',
        'tarefas_rotinas',
        'loja_privilegios',
        'resgates_privilegios',
        'agenda_contatos',
        'inventario_itens',
        'historico_manutencoes',
        'saude_checkins',
        'saude_fichas_medicas',
        'saude_medicamentos',
        'saude_vacinacao',
        'saude_consultas_exames',
        'saude_metricas_vitais',
        'compras_recibos',
        'compras_itens_extraidos',
        'mural_conquistas',
        'mural_fotos',
        'configuracoes_casa'
    ];
BEGIN
    FOREACH tbl IN ARRAY tabelas LOOP
        IF EXISTS (
            SELECT 1 FROM information_schema.tables
            WHERE table_schema = 'familialm' AND table_name = tbl
        ) THEN
            EXECUTE format(
                'ALTER TABLE familialm.%I ADD COLUMN IF NOT EXISTS familia_id UUID REFERENCES familialm.familias(id) ON DELETE CASCADE;',
                tbl
            );
            EXECUTE format(
                'CREATE INDEX IF NOT EXISTS idx_%s_familia_id ON familialm.%I(familia_id);',
                tbl, tbl
            );
        END IF;
    END LOOP;
END $$;

-- Ajustar constraints legadas que impediam multi-tenancy
ALTER TABLE familialm.categorias_financeiras DROP CONSTRAINT IF EXISTS categorias_financeiras_nome_key;
ALTER TABLE familialm.agenda_contatos DROP CONSTRAINT IF EXISTS agenda_contatos_telefone_key;
ALTER TABLE familialm.configuracoes_casa ALTER COLUMN id TYPE VARCHAR(150);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'categorias_financeiras_familia_nome_key'
    ) THEN
        ALTER TABLE familialm.categorias_financeiras
            ADD CONSTRAINT categorias_financeiras_familia_nome_key UNIQUE (familia_id, nome);
    END IF;
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

-- 3. Backfill dos registros existentes para a Família Martel ('00000000-0000-0000-0000-000000000001')
-- Vincular apenas usuários ativos do Familia OS (ou da família Martel) e limpar contas inativas vindas do Signage TV
UPDATE familialm.usuarios
SET familia_id = '00000000-0000-0000-0000-000000000001'
WHERE familia_id IS NULL AND ativo = TRUE;

DO $$
DECLARE
    tbl TEXT;
    tabelas_dados TEXT[] := ARRAY[
        'contas_bancarias',
        'cofrinhos',
        'cofrinhos_aportes',
        'despesas_recorrentes',
        'transacoes_financeiras',
        'integracoes_google',
        'eventos',
        'convidados',
        'eventos_tarefas',
        'cotacoes',
        'cofre_credenciais',
        'tarefas_rotinas',
        'loja_privilegios',
        'resgates_privilegios',
        'agenda_contatos',
        'inventario_itens',
        'historico_manutencoes',
        'saude_checkins',
        'saude_fichas_medicas',
        'saude_medicamentos',
        'saude_vacinacao',
        'saude_consultas_exames',
        'saude_metricas_vitais',
        'compras_recibos',
        'compras_itens_extraidos',
        'mural_conquistas',
        'mural_fotos',
        'configuracoes_casa'
    ];
BEGIN
    FOREACH tbl IN ARRAY tabelas_dados LOOP
        IF EXISTS (
            SELECT 1 FROM information_schema.tables
            WHERE table_schema = 'familialm' AND table_name = tbl
        ) THEN
            EXECUTE format(
                'UPDATE familialm.%I SET familia_id = ''00000000-0000-0000-0000-000000000001'' WHERE familia_id IS NULL;',
                tbl
            );
        END IF;
    END LOOP;
END $$;

-- 4. Funções utilitárias de resolução de Tenant (familia_id) do usuário autenticado
CREATE OR REPLACE FUNCTION familialm.get_user_familia_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = familialm, public
AS $$
    SELECT familia_id
    FROM familialm.usuarios
    WHERE auth_user_id = auth.uid()
      AND ativo = TRUE
      AND familia_id IS NOT NULL
    ORDER BY criado_em ASC
    LIMIT 1;
$$;

GRANT EXECUTE ON FUNCTION familialm.get_user_familia_id() TO anon, authenticated, service_role;

-- Trigger para autopreencher familia_id automaticamente em INSERTs quando omitido pelo cliente
CREATE OR REPLACE FUNCTION familialm.preencher_familia_id_trigger()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = familialm, public
AS $$
DECLARE
    v_familia_id UUID;
BEGIN
    IF NEW.familia_id IS NULL THEN
        v_familia_id := familialm.get_user_familia_id();
        IF v_familia_id IS NOT NULL THEN
            NEW.familia_id := v_familia_id;
        ELSE
            NEW.familia_id := '00000000-0000-0000-0000-000000000001'::UUID;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

DO $$
DECLARE
    tbl TEXT;
    tabelas_trigger TEXT[] := ARRAY[
        'contas_bancarias',
        'cofrinhos',
        'cofrinhos_aportes',
        'despesas_recorrentes',
        'transacoes_financeiras',
        'integracoes_google',
        'eventos',
        'convidados',
        'eventos_tarefas',
        'cotacoes',
        'cofre_credenciais',
        'tarefas_rotinas',
        'loja_privilegios',
        'resgates_privilegios',
        'agenda_contatos',
        'inventario_itens',
        'historico_manutencoes',
        'saude_checkins',
        'saude_fichas_medicas',
        'saude_medicamentos',
        'saude_vacinacao',
        'saude_consultas_exames',
        'saude_metricas_vitais',
        'compras_recibos',
        'compras_itens_extraidos',
        'mural_conquistas',
        'mural_fotos',
        'configuracoes_casa'
    ];
BEGIN
    FOREACH tbl IN ARRAY tabelas_trigger LOOP
        IF EXISTS (
            SELECT 1 FROM information_schema.tables
            WHERE table_schema = 'familialm' AND table_name = tbl
        ) THEN
            EXECUTE format(
                'ALTER TABLE familialm.%I ALTER COLUMN familia_id SET DEFAULT familialm.get_user_familia_id();',
                tbl
            );
            EXECUTE format(
                'DROP TRIGGER IF EXISTS trg_set_familia_id ON familialm.%I;',
                tbl
            );
            EXECUTE format(
                'CREATE TRIGGER trg_set_familia_id BEFORE INSERT ON familialm.%I FOR EACH ROW EXECUTE FUNCTION familialm.preencher_familia_id_trigger();',
                tbl
            );
        END IF;
    END LOOP;
END $$;

-- 5. Políticas de Row Level Security (RLS) Multi-Tenant com isolamento por familia_id
ALTER TABLE familialm.familias ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Acesso familias multi-tenant" ON familialm.familias;
CREATE POLICY "Acesso familias multi-tenant" ON familialm.familias
    FOR ALL
    TO anon, authenticated, service_role
    USING (
        auth.role() = 'service_role'
        OR auth.uid() IS NULL
        OR id = familialm.get_user_familia_id()
        OR familialm.get_user_familia_id() IS NULL
    )
    WITH CHECK (true);

DO $$
DECLARE
    tbl TEXT;
    tabelas_rls TEXT[] := ARRAY[
        'usuarios',
        'contas_bancarias',
        'categorias_financeiras',
        'cofrinhos',
        'cofrinhos_aportes',
        'despesas_recorrentes',
        'transacoes_financeiras',
        'integracoes_google',
        'eventos',
        'convidados',
        'eventos_tarefas',
        'cotacoes',
        'cofre_credenciais',
        'tarefas_rotinas',
        'loja_privilegios',
        'resgates_privilegios',
        'agenda_contatos',
        'inventario_itens',
        'historico_manutencoes',
        'saude_checkins',
        'saude_fichas_medicas',
        'saude_medicamentos',
        'saude_vacinacao',
        'saude_consultas_exames',
        'saude_metricas_vitais',
        'compras_recibos',
        'compras_itens_extraidos',
        'mural_conquistas',
        'mural_fotos',
        'configuracoes_casa'
    ];
BEGIN
    FOREACH tbl IN ARRAY tabelas_rls LOOP
        IF EXISTS (
            SELECT 1 FROM information_schema.tables
            WHERE table_schema = 'familialm' AND table_name = tbl
        ) THEN
            EXECUTE format('ALTER TABLE familialm.%I ENABLE ROW LEVEL SECURITY;', tbl);
            EXECUTE format('DROP POLICY IF EXISTS "Isolamento multi-tenant familia" ON familialm.%I;', tbl);
            EXECUTE format(
                'CREATE POLICY "Isolamento multi-tenant familia" ON familialm.%I
                 FOR ALL
                 TO anon, authenticated, service_role
                 USING (
                     auth.role() = ''service_role''
                     OR familia_id IS NULL
                     OR familia_id = COALESCE(familialm.get_user_familia_id(), ''00000000-0000-0000-0000-000000000001''::UUID)
                 )
                 WITH CHECK (
                     auth.role() = ''service_role''
                     OR familia_id IS NULL
                     OR familia_id = COALESCE(familialm.get_user_familia_id(), ''00000000-0000-0000-0000-000000000001''::UUID)
                 );',
                tbl
            );
        END IF;
    END LOOP;
END $$;

-- Garantir permissões no schema familialm
GRANT USAGE ON SCHEMA familialm TO anon, authenticated, service_role;
GRANT ALL ON ALL TABLES IN SCHEMA familialm TO anon, authenticated, service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA familialm TO anon, authenticated, service_role;

NOTIFY pgrst, 'reload schema';
