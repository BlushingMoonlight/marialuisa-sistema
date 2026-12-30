// O trecho do Compose que liga a cópia do banco (instalacao/copia.compose.yml, DEC-624), gerado do instalacao/copia.sh. Nunca edite o trecho à
// mão: mude o copia.sh ou o molde aqui. O testes/n8n/copia_do_banco.mjs confere que os dois batem.
// Uso: node scripts/copia_compose.mjs [--gravar]
import fs from 'node:fs'; import { fileURLToPath } from 'node:url';
export const DESTINO = 'instalacao/copia.compose.yml';
const FIM = 'FIM_DO_COPIA_SH';
export function trecho(sh, imagem = 'postgres:16-alpine') {
  if (sh.includes(FIM) || /[ \t]$/m.test(sh) || !sh.endsWith('\n')) throw new Error(`instalacao/copia.sh: não pode ter "${FIM}" nem espaço no fim da linha, e termina com uma linha nova`);
  // No Compose, "$" sozinho é variável: "$$" é o "$" do programa.
  const programa = `cat > /copia.sh <<'${FIM}'\n${sh}${FIM}\nexec sh /copia.sh laco\n`.replaceAll('$', () => '$$')
    .split('\n').map(l => l ? '        ' + l : '').join('\n');
  return `  # >>> COMEÇO: a cópia do banco (DEC-624), a cada 2 dias, 8 dias de guarda. Adaptação: o conector do Dokploy não tem tarefas agendadas.
  # >>> Gerado do instalacao/copia.sh: não edite aqui. Pede a linha "maria-copias:" no "volumes:" do fim. Tirar os dois desfaz tudo.
  maria-copia:
    image: ${imagem}
    restart: unless-stopped
    depends_on:
      maria-banco: { condition: service_healthy }
    environment:
      PGHOST: maria-banco
      PGUSER: \${POSTGRES_USER:?falta}
      PGPASSWORD: \${POSTGRES_PASSWORD:?falta}
      BANCO_N8N: \${POSTGRES_DB:?falta}
    volumes: ['maria-copias:/copias']
    tmpfs: [/var/lib/postgresql/data]
    networks: [maria-interna]
    mem_limit: 256m
    cpus: 0.5
    cpu_shares: 128
    pids_limit: 64
    cap_drop: [ALL]
    security_opt: ['no-new-privileges:true']
    stop_grace_period: 30s
    logging:
      driver: json-file
      options: { max-size: 1m, max-file: '2' }
    healthcheck:
      # Doente quando a última cópia boa passou de 60 horas.
      test: ['CMD-SHELL', 'find /copias -name "ml-*.dump" -mmin -3600 | grep -q .']
      interval: 10m
      start_period: 30m
    entrypoint:
      - sh
      - -c
      - |
${programa}  # <<< FIM: a cópia do banco
`;
}
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const novo = trecho(fs.readFileSync('instalacao/copia.sh', 'utf8'));
  if (process.argv.includes('--gravar')) { fs.writeFileSync(DESTINO, novo); console.log(`Gravado: ${DESTINO}`); }
  else if (!fs.existsSync(DESTINO) || fs.readFileSync(DESTINO, 'utf8') !== novo) { console.log(`${DESTINO} não bate com o instalacao/copia.sh: rode node scripts/copia_compose.mjs --gravar`); process.exit(1); }
  else console.log(`${DESTINO}: igual ao instalacao/copia.sh`);
}
