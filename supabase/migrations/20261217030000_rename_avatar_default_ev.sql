-- ============================================================================
-- MIGRAÇÃO: Definir "Ev" como nome padrão do Avatar Agêntico (Família & Pessoal)
-- ============================================================================

ALTER TABLE familialm.usuarios
    ALTER COLUMN nome_muse_pessoal SET DEFAULT 'Ev';

ALTER TABLE familialm.seguranca_criptografia
    ALTER COLUMN nome_agente SET DEFAULT 'Ev';

UPDATE familialm.usuarios
SET nome_muse_pessoal = 'Ev'
WHERE nome_muse_pessoal IS NULL
   OR nome_muse_pessoal IN ('Meu Muse', 'Muse Pessoal', 'Muse', 'Eva');

UPDATE familialm.seguranca_criptografia
SET nome_agente = 'Ev'
WHERE nome_agente IN ('Muse Familiar', 'Muse da Casa', 'Muse', 'Eva');
