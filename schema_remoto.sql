-- ====================================================================================
-- SCRIPT DE CRIAÇÃO DO BANCO DE DADOS (DDL) COM SCHEMA DEDICADO
-- Banco: PostgreSQL (Supabase Remoto)
-- Schema: familialm
-- Padrão de Nomenclatura: pt-BR
-- ====================================================================================

-- 1. Criação do Schema Dedicado
CREATE SCHEMA IF NOT EXISTS familialm;

-- Garantir que a extensão uuid-ossp esteja disponível
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Conceder permissões para que os papéis padrões do Supabase possam acessar o novo schema
GRANT USAGE ON SCHEMA familialm TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA familialm GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA familialm GRANT ALL ON ROUTINES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA familialm GRANT ALL ON SEQUENCES TO anon, authenticated, service_role;

-- ====================================================================================
-- 0. TENANTS (FAMÍLIAS / CASAS) E USUÁRIOS
-- (Isolamento Multi-Tenant + Link direto com o Supabase Auth compartilhado com Signage TV)
-- ====================================================================================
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

DO $$ BEGIN
    CREATE TYPE familialm.tipo_perfil AS ENUM ('pai_admin', 'filho_membro', 'cuidador');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

CREATE TABLE IF NOT EXISTS familialm.usuarios (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    familia_id UUID REFERENCES familialm.familias(id) ON DELETE CASCADE,
    nome VARCHAR(255) NOT NULL,
    email VARCHAR(255),
    perfil familialm.tipo_perfil NOT NULL,
    saldo_moedas INT DEFAULT 0,
    avatar_url TEXT,
    auth_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ativo BOOLEAN DEFAULT TRUE,
    cor_tema VARCHAR(20) DEFAULT '#4f46e5',
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- ====================================================================================
-- 1. FINANÇAS FAMILIARES
-- ====================================================================================
DO $$ BEGIN
    CREATE TYPE familialm.tipo_transacao AS ENUM ('receita', 'despesa_fixa', 'despesa_variavel', 'assinatura');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
    CREATE TYPE familialm.status_pagamento AS ENUM ('pendente', 'pago', 'atrasado');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

CREATE TABLE IF NOT EXISTS familialm.contas_bancarias (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nome VARCHAR(100) NOT NULL,
    instituicao VARCHAR(100),
    saldo_atual DECIMAL(10,2) DEFAULT 0.00,
    cor VARCHAR(20) DEFAULT '#4f46e5',
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.categorias_financeiras (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nome VARCHAR(100) NOT NULL,
    icone VARCHAR(50),
    cor VARCHAR(20)
);

CREATE TABLE IF NOT EXISTS familialm.cofrinhos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nome VARCHAR(255) NOT NULL,
    meta_valor DECIMAL(10,2) NOT NULL,
    saldo_atual DECIMAL(10,2) DEFAULT 0.00,
    data_limite DATE,
    icone VARCHAR(50)
);

CREATE TABLE IF NOT EXISTS familialm.despesas_recorrentes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nome VARCHAR(100) NOT NULL,
    tipo VARCHAR(50) NOT NULL DEFAULT 'emprestimo', -- 'emprestimo', 'financiamento', 'despesa_fixa', 'assinatura'
    valor_parcela DECIMAL(10,2) NOT NULL,
    dia_vencimento INT NOT NULL CHECK (dia_vencimento BETWEEN 1 AND 31),
    total_parcelas INT,
    parcelas_pagas INT DEFAULT 0,
    saldo_devedor_total DECIMAL(10,2),
    conta_padrao_id UUID REFERENCES familialm.contas_bancarias(id) ON DELETE SET NULL,
    palavras_chave_extrato TEXT,
    ativo BOOLEAN DEFAULT TRUE,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.transacoes_financeiras (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES familialm.usuarios(id),
    categoria_id UUID REFERENCES familialm.categorias_financeiras(id),
    conta_id UUID REFERENCES familialm.contas_bancarias(id) ON DELETE SET NULL,
    cofrinho_id UUID REFERENCES familialm.cofrinhos(id) ON DELETE SET NULL,
    recorrencia_id UUID REFERENCES familialm.despesas_recorrentes(id) ON DELETE SET NULL,
    tipo familialm.tipo_transacao NOT NULL,
    descricao VARCHAR(255) NOT NULL,
    valor DECIMAL(10,2) NOT NULL,
    data_vencimento DATE NOT NULL,
    data_pagamento DATE,
    status familialm.status_pagamento DEFAULT 'pendente',
    observacoes TEXT,
    comprovante_url TEXT,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.cofrinhos_aportes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    cofrinho_id UUID REFERENCES familialm.cofrinhos(id) ON DELETE CASCADE,
    conta_id UUID REFERENCES familialm.contas_bancarias(id) ON DELETE SET NULL,
    tipo VARCHAR(20) NOT NULL, -- 'deposito' ou 'resgate'
    valor DECIMAL(10,2) NOT NULL,
    descricao VARCHAR(255),
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- ====================================================================================
-- 2. PLANEJAMENTO DE EVENTOS & COTAÇÕES
-- ====================================================================================
CREATE TABLE IF NOT EXISTS familialm.integracoes_google (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    email VARCHAR(255) NOT NULL,
    access_token TEXT NOT NULL,
    refresh_token TEXT,
    token_expires_at TIMESTAMP WITH TIME ZONE,
    calendar_id VARCHAR(255) DEFAULT 'primary',
    ativo BOOLEAN DEFAULT TRUE,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.eventos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nome VARCHAR(255) NOT NULL,
    data_evento TIMESTAMP WITH TIME ZONE NOT NULL,
    data_fim TIMESTAMP WITH TIME ZONE,
    tipo VARCHAR(50) DEFAULT 'outro', -- 'aniversario', 'viagem', 'ferias', 'churrasco', 'reuniao', 'outro'
    local VARCHAR(255),
    destino VARCHAR(255),
    descricao TEXT,
    orcamento_estimado DECIMAL(10,2),
    roteiro_viagem JSONB,
    google_event_id VARCHAR(255),
    sincronizado_google BOOLEAN DEFAULT FALSE,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

DO $$ BEGIN
    CREATE TYPE familialm.status_rsvp AS ENUM ('pendente', 'confirmado', 'recusado');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

CREATE TABLE IF NOT EXISTS familialm.convidados (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    evento_id UUID REFERENCES familialm.eventos(id) ON DELETE CASCADE,
    nome VARCHAR(255) NOT NULL,
    telefone VARCHAR(20),
    status familialm.status_rsvp DEFAULT 'pendente',
    adultos INT DEFAULT 1,
    criancas INT DEFAULT 0,
    restricoes_alimentares TEXT,
    itens_que_leva TEXT,
    convite_enviado_em TIMESTAMP WITH TIME ZONE,
    status_envio VARCHAR(50) DEFAULT 'nao_enviado',
    resposta_texto TEXT,
    mensagem_id VARCHAR(255)
);

CREATE TABLE IF NOT EXISTS familialm.eventos_tarefas (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    evento_id UUID REFERENCES familialm.eventos(id) ON DELETE CASCADE,
    titulo VARCHAR(255) NOT NULL,
    responsavel_id UUID REFERENCES familialm.usuarios(id) ON DELETE SET NULL,
    concluida BOOLEAN DEFAULT FALSE,
    prazo DATE,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

DO $$ BEGIN
    CREATE TYPE familialm.status_cotacao AS ENUM ('em_analise', 'aprovada', 'rejeitada');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

CREATE TABLE IF NOT EXISTS familialm.cotacoes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    evento_id UUID REFERENCES familialm.eventos(id) ON DELETE CASCADE,
    item_ou_servico VARCHAR(255) NOT NULL,
    fornecedor VARCHAR(255) NOT NULL,
    valor DECIMAL(10,2) NOT NULL,
    status familialm.status_cotacao DEFAULT 'em_analise',
    pago BOOLEAN DEFAULT FALSE,
    categoria VARCHAR(50) DEFAULT 'geral',
    link_anexo TEXT,
    observacoes TEXT
);

-- ====================================================================================
-- 3. COFRE DE SENHAS
-- ====================================================================================
DO $$ BEGIN
    CREATE TYPE familialm.nivel_cofre AS ENUM ('master', 'compartilhado');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

CREATE TABLE IF NOT EXISTS familialm.cofre_credenciais (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    titulo VARCHAR(255) NOT NULL,
    nivel familialm.nivel_cofre NOT NULL,
    login_usuario VARCHAR(255),
    senha_criptografada TEXT NOT NULL,
    url_acesso TEXT,
    notas_seguras TEXT,
    criado_por UUID REFERENCES familialm.usuarios(id)
);

-- ====================================================================================
-- 4. ROTINAS E GAMIFICAÇÃO
-- ====================================================================================
DO $$ BEGIN
    CREATE TYPE familialm.recorrencia_tarefa AS ENUM ('unica', 'diaria', 'semanal', 'mensal');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

CREATE TABLE IF NOT EXISTS familialm.tarefas_rotinas (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    titulo VARCHAR(255) NOT NULL,
    responsavel_id UUID REFERENCES familialm.usuarios(id),
    aberta_para_todos BOOLEAN DEFAULT FALSE,
    recorrencia familialm.recorrencia_tarefa NOT NULL,
    dias_semana VARCHAR(100), -- Ex: Segunda, Quarta, Sexta (quando semanal)
    dia_mes INT, -- Ex: 5, 10, 20 (quando mensal)
    moedas_recompensa INT DEFAULT 0,
    data_limite TIMESTAMP WITH TIME ZONE,
    esta_concluida BOOLEAN DEFAULT FALSE,
    ultima_conclusao_data DATE,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.loja_privilegios (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    titulo VARCHAR(255) NOT NULL,
    custo_moedas INT NOT NULL,
    icone VARCHAR(50),
    estoque_disponivel INT,
    descricao TEXT,
    ativo BOOLEAN DEFAULT TRUE,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.resgates_privilegios (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    privilegio_id UUID REFERENCES familialm.loja_privilegios(id) ON DELETE CASCADE,
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    moedas_gastas INT NOT NULL,
    status VARCHAR(50) DEFAULT 'aprovado',
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- ====================================================================================
-- 5. INVENTÁRIO, MANUTENÇÕES E CONTATOS
-- ====================================================================================
CREATE TABLE IF NOT EXISTS familialm.agenda_contatos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nome VARCHAR(255) NOT NULL,
    categoria VARCHAR(50) DEFAULT 'amigos', -- 'familia', 'amigos', 'medicos', 'servicos', 'apoio'
    especialidade VARCHAR(100),
    membro_id UUID REFERENCES familialm.usuarios(id) ON DELETE SET NULL,
    grau_parentesco VARCHAR(50),
    telefone VARCHAR(50) NOT NULL,
    email VARCHAR(255),
    foto_uri TEXT,
    eh_emergencia BOOLEAN DEFAULT FALSE,
    origem VARCHAR(50) DEFAULT 'agenda_telefone',
    observacoes TEXT,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.inventario_itens (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nome VARCHAR(255) NOT NULL,
    localizacao VARCHAR(255) NOT NULL,
    quantidade INT DEFAULT 1,
    data_compra DATE,
    data_fim_garantia DATE,
    caminho_nota_fiscal TEXT,
    caminho_manual TEXT
);

CREATE TABLE IF NOT EXISTS familialm.historico_manutencoes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    item_id UUID REFERENCES familialm.inventario_itens(id) ON DELETE SET NULL,
    prestador_id UUID REFERENCES familialm.agenda_contatos(id) ON DELETE SET NULL,
    descricao TEXT NOT NULL,
    data_servico DATE NOT NULL,
    custo DECIMAL(10,2),
    data_proxima_manutencao DATE
);

-- ====================================================================================
-- 6. SAÚDE INTEGRAL
-- ====================================================================================
CREATE TABLE IF NOT EXISTS familialm.saude_checkins (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    nivel_humor INT CHECK (nivel_humor BETWEEN 1 AND 5),
    motivo TEXT,
    notas_diario TEXT,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.saude_fichas_medicas (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    tipo_sanguineo VARCHAR(5),
    alergias TEXT,
    medicamentos_uso_continuo TEXT,
    numero_plano_saude VARCHAR(100),
    carteirinha_plano_url TEXT,
    numero_plano_odontologico VARCHAR(100),
    carteirinha_odonto_url TEXT,
    resumo_clinico_ia TEXT,
    orientacoes_medico_ia TEXT,
    atualizado_ia_em TIMESTAMP WITH TIME ZONE
);

CREATE TABLE IF NOT EXISTS familialm.saude_medicamentos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    nome_remedio VARCHAR(255) NOT NULL,
    dosagem VARCHAR(100) NOT NULL,
    horario VARCHAR(50) NOT NULL,
    foi_tomado_hoje BOOLEAN DEFAULT FALSE,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.saude_vacinacao (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    nome_vacina VARCHAR(255) NOT NULL,
    dose VARCHAR(50) DEFAULT '1ª Dose',
    data_aplicacao DATE NOT NULL,
    data_proxima_dose DATE,
    lote VARCHAR(100),
    local_aplicacao VARCHAR(255),
    observacoes TEXT,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.saude_consultas_exames (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    tipo VARCHAR(50) NOT NULL, -- 'consulta' ou 'exame'
    titulo VARCHAR(255) NOT NULL,
    especialista_ou_clinica VARCHAR(255),
    data_agendada TIMESTAMP WITH TIME ZONE,
    data_retorno DATE,
    observacoes TEXT,
    resultado TEXT,
    link_anexo TEXT,
    status VARCHAR(50) DEFAULT 'agendado', -- 'a_agendar', 'agendado', 'concluido', 'cancelado'
    contato_id UUID REFERENCES familialm.agenda_contatos(id) ON DELETE SET NULL,
    evento_id UUID REFERENCES familialm.eventos(id) ON DELETE SET NULL,
    concluido BOOLEAN DEFAULT FALSE,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.saude_metricas_vitais (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    tipo_metrica VARCHAR(50) NOT NULL, -- 'pressao', 'glicemia', 'peso', 'altura', 'temperatura'
    valor_principal DECIMAL(8,2) NOT NULL,
    valor_secundario DECIMAL(8,2),
    unidade VARCHAR(30) NOT NULL,
    observacao VARCHAR(255),
    data_medicao TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- ====================================================================================
-- 7. COMPRAS INTELIGENTES (OCR / IA)
-- ====================================================================================
CREATE TABLE IF NOT EXISTS familialm.compras_recibos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    fornecedor VARCHAR(255),
    data_compra DATE,
    valor_total DECIMAL(10,2),
    caminho_imagem_recibo TEXT,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.compras_itens_extraidos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    recibo_id UUID REFERENCES familialm.compras_recibos(id) ON DELETE CASCADE,
    nome_produto VARCHAR(255) NOT NULL,
    quantidade DECIMAL(10,3) DEFAULT 1.000,
    valor_unitario DECIMAL(10,2) NOT NULL,
    categoria_sugerida VARCHAR(100)
);

-- ====================================================================================
-- 8. MURAL DE CONQUISTAS E ÁLBUM
-- ====================================================================================
CREATE TABLE IF NOT EXISTS familialm.mural_conquistas (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    titulo VARCHAR(255) NOT NULL,
    descricao TEXT,
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE SET NULL,
    data_conquista DATE NOT NULL,
    caminho_foto TEXT,
    total_reacoes INT DEFAULT 0,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS familialm.mural_fotos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    titulo VARCHAR(255) NOT NULL,
    autor_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    eh_privado BOOLEAN DEFAULT FALSE,
    caminho_imagem TEXT NOT NULL,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- ====================================================================================
-- 9. CONFIGURAÇÕES DA CASA
-- ====================================================================================
CREATE TABLE IF NOT EXISTS familialm.configuracoes_casa (
    id VARCHAR(150) PRIMARY KEY,
    familia_id UUID REFERENCES familialm.familias(id) ON DELETE CASCADE,
    valor JSONB NOT NULL,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- ====================================================================================
-- 10. ESTRUTURA MULTI-TENANT (COLUNAS familia_id, TRIGGERS E RLS)
-- ====================================================================================
DO $$
DECLARE
    tbl TEXT;
    tabelas TEXT[] := ARRAY[
        'usuarios', 'contas_bancarias', 'categorias_financeiras', 'cofrinhos',
        'cofrinhos_aportes', 'despesas_recorrentes', 'transacoes_financeiras',
        'integracoes_google', 'eventos', 'convidados', 'eventos_tarefas',
        'cotacoes', 'cofre_credenciais', 'tarefas_rotinas', 'loja_privilegios',
        'resgates_privilegios', 'agenda_contatos', 'inventario_itens',
        'historico_manutencoes', 'saude_checkins', 'saude_fichas_medicas',
        'saude_medicamentos', 'saude_vacinacao', 'saude_consultas_exames',
        'saude_metricas_vitais', 'compras_recibos', 'compras_itens_extraidos',
        'mural_conquistas', 'mural_fotos', 'configuracoes_casa'
    ];
BEGIN
    FOREACH tbl IN ARRAY tabelas LOOP
        EXECUTE format('ALTER TABLE familialm.%I ADD COLUMN IF NOT EXISTS familia_id UUID REFERENCES familialm.familias(id) ON DELETE CASCADE;', tbl);
        EXECUTE format('CREATE INDEX IF NOT EXISTS idx_%s_familia_id ON familialm.%I(familia_id);', tbl, tbl);
    END LOOP;
END $$;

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

-- Garantir concessões nas tabelas recém criadas
GRANT ALL ON ALL TABLES IN SCHEMA familialm TO anon, authenticated, service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA familialm TO anon, authenticated, service_role;

-- ====================================================================================
-- 9. BUCKETS DE STORAGE (Prefixados para isolamento)
-- ====================================================================================
INSERT INTO storage.buckets (id, name, public) VALUES
    ('familia-os-recibos', 'familia-os-recibos', true),
    ('familia-os-documentos', 'familia-os-documentos', true),
    ('familia-os-fotos', 'familia-os-fotos', true)
ON CONFLICT (id) DO NOTHING;

DO $$ 
BEGIN
    CREATE POLICY "Familia OS: Acesso aos buckets do projeto"
    ON storage.objects
    FOR ALL
    TO anon, authenticated
    USING (bucket_id IN ('familia-os-recibos', 'familia-os-documentos', 'familia-os-fotos'))
    WITH CHECK (bucket_id IN ('familia-os-recibos', 'familia-os-documentos', 'familia-os-fotos'));
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

