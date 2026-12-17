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


-- ====================================================================================
-- 10. MUSE SOBERANO MULTI-TENANT (CHAVE PESSOAL / FAMÍLIA) & CRIPTOGRAFIA EM 2 CAMADAS
-- Camada 1: Cofre Zero-Knowledge Client-Side (AES-256-GCM + PBKDF2-SHA256 310k, enc:v1:)
-- Camada 2: Enclave RAM do Agente por Família/Membro + Crypto-Shredding (senc:v1:)
-- ====================================================================================

-- 10.1 Evoluções retrocompatíveis em tabelas existentes
ALTER TABLE familialm.usuarios
    ADD COLUMN IF NOT EXISTS telefone VARCHAR(30);

ALTER TABLE familialm.usuarios
    ADD COLUMN IF NOT EXISTS shred_salt_pessoal TEXT DEFAULT md5(random()::text || clock_timestamp()::text);

ALTER TABLE familialm.usuarios
    ADD COLUMN IF NOT EXISTS nome_muse_pessoal VARCHAR(80) DEFAULT 'Ev';

ALTER TABLE familialm.usuarios
    ADD COLUMN IF NOT EXISTS voz_muse_pessoal VARCHAR(80) DEFAULT 'pt-BR-Francisca';

ALTER TABLE familialm.usuarios
    ADD COLUMN IF NOT EXISTS avatar_muse_pessoal JSONB DEFAULT '{"especie":"raposinha","corPrincipal":"#6366f1","corSecundaria":"#ec4899","olhos":"fofos_brilhantes","acessorio":"fones_ouvido","expressaoPadrao":"sorridente"}'::jsonb;

ALTER TABLE familialm.cofre_credenciais
    ADD COLUMN IF NOT EXISTS versao_criptografia VARCHAR(30) DEFAULT 'v1-aes256gcm';

-- 10.2 Metadados Zero-Knowledge & Políticas do Agente Muse por Família (Tenant)
CREATE TABLE IF NOT EXISTS familialm.seguranca_criptografia (
    familia_id UUID PRIMARY KEY REFERENCES familialm.familias(id) ON DELETE CASCADE,
    salt_b64 TEXT NOT NULL DEFAULT '',
    iteracoes INTEGER NOT NULL DEFAULT 310000,
    verificador_zk TEXT NOT NULL DEFAULT '',
    shred_salt_familia TEXT NOT NULL DEFAULT md5(random()::text || clock_timestamp()::text),
    modo_ia_soberana VARCHAR(40) NOT NULL DEFAULT 'hibrido_blindado', -- 'local_ollama', 'hibrido_blindado', 'nuvem_zero_treino'
    ollama_base_url TEXT DEFAULT 'https://ollama.raevan.com.br/v1',
    ollama_modelo VARCHAR(80) DEFAULT 'qwen3:8b',
    mascarar_pii BOOLEAN NOT NULL DEFAULT TRUE,
    exigir_aprovacao_acoes BOOLEAN NOT NULL DEFAULT TRUE,
    limite_aprovacao_financeira NUMERIC(12,2) NOT NULL DEFAULT 100.00,
    nome_agente VARCHAR(80) NOT NULL DEFAULT 'Ev',
    personalidade_agente VARCHAR(60) NOT NULL DEFAULT 'estrategista_acolhedor',
    voz_preferida VARCHAR(80) NOT NULL DEFAULT 'pt-BR-Francisca',
    avatar_estilo VARCHAR(40) NOT NULL DEFAULT 'corujinha',
    avatar_config JSONB NOT NULL DEFAULT '{"especie":"corujinha","corPrincipal":"#10b981","corSecundaria":"#3b82f6","olhos":"fofos_brilhantes","acessorio":"oculos_nerd","expressaoPadrao":"sorridente"}'::jsonb,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

ALTER TABLE familialm.seguranca_criptografia
    ADD COLUMN IF NOT EXISTS avatar_config JSONB NOT NULL DEFAULT '{"especie":"corujinha","corPrincipal":"#10b981","corSecundaria":"#3b82f6","olhos":"fofos_brilhantes","acessorio":"oculos_nerd","expressaoPadrao":"sorridente"}'::jsonb;

ALTER TABLE familialm.seguranca_criptografia
    ADD COLUMN IF NOT EXISTS ha_base_url TEXT DEFAULT 'https://ha.raevan.com.br';

ALTER TABLE familialm.seguranca_criptografia
    ADD COLUMN IF NOT EXISTS ha_token_enc TEXT DEFAULT '';

-- 10.3 Memórias do Muse (Separadas por Escopo: 'pessoal' do Membro vs 'familia' da Casa)
CREATE TABLE IF NOT EXISTS familialm.muse_memorias (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    familia_id UUID NOT NULL REFERENCES familialm.familias(id) ON DELETE CASCADE,
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    escopo VARCHAR(20) NOT NULL DEFAULT 'familia', -- 'pessoal' ou 'familia'
    categoria VARCHAR(50) NOT NULL DEFAULT 'preferencia',
    conteudo TEXT NOT NULL,
    criptografado_e2ee BOOLEAN NOT NULL DEFAULT FALSE,
    origem VARCHAR(40) NOT NULL DEFAULT 'chat',
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_muse_memorias_escopo
    ON familialm.muse_memorias(familia_id, escopo, usuario_id, criado_em DESC);

-- 10.4 Missões & Planos de Ação em 2º Plano (Background Agent Missions)
CREATE TABLE IF NOT EXISTS familialm.muse_missoes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    familia_id UUID NOT NULL REFERENCES familialm.familias(id) ON DELETE CASCADE,
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE SET NULL,
    escopo VARCHAR(20) NOT NULL DEFAULT 'familia', -- 'pessoal' ou 'familia'
    criado_por_nome VARCHAR(120),
    titulo VARCHAR(255) NOT NULL,
    objetivo TEXT NOT NULL,
    status VARCHAR(40) NOT NULL DEFAULT 'em_andamento',
    tipo_missao VARCHAR(50) NOT NULL DEFAULT 'plano_acao',
    passos_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    resultado_final TEXT,
    origem VARCHAR(40) NOT NULL DEFAULT 'web',
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_muse_missoes_escopo
    ON familialm.muse_missoes(familia_id, escopo, usuario_id, criado_em DESC);

-- 10.5 Fila de Aprovação Humana (Human-in-the-Loop & Hierarquia Pais vs Filhos)
CREATE TABLE IF NOT EXISTS familialm.muse_aprovacoes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    familia_id UUID NOT NULL REFERENCES familialm.familias(id) ON DELETE CASCADE,
    solicitante_usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE SET NULL,
    solicitante_nome VARCHAR(120),
    solicitante_perfil VARCHAR(40),
    escopo VARCHAR(20) NOT NULL DEFAULT 'familia',
    missao_id UUID REFERENCES familialm.muse_missoes(id) ON DELETE SET NULL,
    tipo_acao VARCHAR(60) NOT NULL,
    titulo_acao VARCHAR(255) NOT NULL,
    descricao_impacto TEXT NOT NULL,
    nivel_risco VARCHAR(20) NOT NULL DEFAULT 'medio',
    payload_acao JSONB NOT NULL DEFAULT '{}'::jsonb,
    status VARCHAR(30) NOT NULL DEFAULT 'pendente',
    decidido_por VARCHAR(120),
    resultado_execucao TEXT,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    decidido_em TIMESTAMP WITH TIME ZONE
);

CREATE INDEX IF NOT EXISTS idx_muse_aprovacoes_familia_status
    ON familialm.muse_aprovacoes(familia_id, status, criado_em DESC);

-- 10.6 Muse Spaces (Espaços Sob Medida Pessoais ou da Família com Criptografia E2EE)
CREATE TABLE IF NOT EXISTS familialm.muse_espacos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    familia_id UUID NOT NULL REFERENCES familialm.familias(id) ON DELETE CASCADE,
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    escopo VARCHAR(20) NOT NULL DEFAULT 'familia', -- 'pessoal' ou 'familia'
    titulo VARCHAR(200) NOT NULL,
    icone VARCHAR(20) NOT NULL DEFAULT '✨',
    cor_tema VARCHAR(30) NOT NULL DEFAULT '#10b981',
    descricao TEXT,
    prompt_origem TEXT,
    criptografado_e2ee BOOLEAN NOT NULL DEFAULT FALSE,
    dados_estruturados JSONB NOT NULL DEFAULT '{}'::jsonb,
    conteudo_e2ee TEXT,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_muse_espacos_escopo
    ON familialm.muse_espacos(familia_id, escopo, usuario_id, atualizado_em DESC);

-- 10.7 Histórico de Conversas Criptografadas (Pessoal vs Família | Web, Android, Voz, WhatsApp)
CREATE TABLE IF NOT EXISTS familialm.muse_conversas (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    familia_id UUID NOT NULL REFERENCES familialm.familias(id) ON DELETE CASCADE,
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE CASCADE,
    escopo VARCHAR(20) NOT NULL DEFAULT 'familia', -- 'pessoal' ou 'familia'
    superficie VARCHAR(30) NOT NULL DEFAULT 'web',
    papel VARCHAR(20) NOT NULL,
    conteudo TEXT NOT NULL,
    criptografado_e2ee BOOLEAN NOT NULL DEFAULT FALSE,
    metadados JSONB NOT NULL DEFAULT '{}'::jsonb,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_muse_conversas_escopo
    ON familialm.muse_conversas(familia_id, escopo, usuario_id, superficie, criado_em DESC);

-- 10.8 Trilha de Auditoria Imutável Encadeada por Hash SHA-256 (Tamper-Evident Chain)
CREATE TABLE IF NOT EXISTS familialm.muse_auditoria_seguranca (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    sequencia BIGSERIAL,
    familia_id UUID NOT NULL REFERENCES familialm.familias(id) ON DELETE CASCADE,
    usuario_id UUID REFERENCES familialm.usuarios(id) ON DELETE SET NULL,
    escopo VARCHAR(20) NOT NULL DEFAULT 'familia',
    evento VARCHAR(80) NOT NULL,
    ator VARCHAR(120) NOT NULL DEFAULT 'muse_agent',
    resumo TEXT NOT NULL,
    hash_anterior VARCHAR(64) NOT NULL,
    hash_atual VARCHAR(64) NOT NULL,
    criado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_muse_auditoria_familia_seq
    ON familialm.muse_auditoria_seguranca(familia_id, sequencia DESC);

-- 10.9 Triggers de Tenant e Políticas RLS Multi-Tenant
DO $$
DECLARE
    tbl TEXT;
    novas_tabelas TEXT[] := ARRAY[
        'seguranca_criptografia',
        'muse_memorias',
        'muse_missoes',
        'muse_aprovacoes',
        'muse_espacos',
        'muse_conversas',
        'muse_auditoria_seguranca'
    ];
BEGIN
    FOREACH tbl IN ARRAY novas_tabelas LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS trg_set_familia_id ON familialm.%I;', tbl);
        EXECUTE format(
            'CREATE TRIGGER trg_set_familia_id BEFORE INSERT ON familialm.%I FOR EACH ROW EXECUTE FUNCTION familialm.preencher_familia_id_trigger();',
            tbl
        );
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
    END LOOP;
END $$;

GRANT ALL ON ALL TABLES IN SCHEMA familialm TO anon, authenticated, service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA familialm TO anon, authenticated, service_role;
NOTIFY pgrst, 'reload schema';
