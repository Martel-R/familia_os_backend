-- Migração: Credenciais Multi-Tenant Criptografadas (Enclave AES-256-GCM) do Home Assistant para o Agente Ev
ALTER TABLE familialm.seguranca_criptografia
    ADD COLUMN IF NOT EXISTS ha_base_url TEXT DEFAULT 'https://ha.raevan.com.br';

ALTER TABLE familialm.seguranca_criptografia
    ADD COLUMN IF NOT EXISTS ha_token_enc TEXT DEFAULT '';
