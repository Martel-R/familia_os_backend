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
    ADD COLUMN IF NOT EXISTS nome_muse_pessoal VARCHAR(80) DEFAULT 'Meu Muse';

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
    nome_agente VARCHAR(80) NOT NULL DEFAULT 'Muse Familiar',
    personalidade_agente VARCHAR(60) NOT NULL DEFAULT 'estrategista_acolhedor',
    voz_preferida VARCHAR(80) NOT NULL DEFAULT 'pt-BR-Francisca',
    avatar_estilo VARCHAR(40) NOT NULL DEFAULT 'corujinha',
    avatar_config JSONB NOT NULL DEFAULT '{"especie":"corujinha","corPrincipal":"#10b981","corSecundaria":"#3b82f6","olhos":"fofos_brilhantes","acessorio":"oculos_nerd","expressaoPadrao":"sorridente"}'::jsonb,
    atualizado_em TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

ALTER TABLE familialm.seguranca_criptografia
    ADD COLUMN IF NOT EXISTS avatar_config JSONB NOT NULL DEFAULT '{"especie":"corujinha","corPrincipal":"#10b981","corSecundaria":"#3b82f6","olhos":"fofos_brilhantes","acessorio":"oculos_nerd","expressaoPadrao":"sorridente"}'::jsonb;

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
