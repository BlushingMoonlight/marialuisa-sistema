# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-038**.

## Em aberto

A Q-030 foi respondida pelo Jean em 01/12/2026 (DEC-069). A Q-031 veio do PR do banco sem Supabase (DEC-066). O plano
de abrir o projeto (DEC-070) abriu as Q-032 a Q-037; o porquê de cada uma está em
[planos/abrir-o-projeto.md](planos/abrir-o-projeto.md).

### Q-031 — Os comandos também por um gatilho próprio, num conector com aprovação

(DEC-066, ADR 0009) Hoje os 7 comandos rodam pelo `execute_workflow` do conector "n8n Maria Luísa": ele exige que
cada comando tenha um gatilho de Webhook, com um endereço que, se vazar, dispara o comando sem o Projeto, e devolve só
o número da execução (o resultado se lê depois pela "Ler estado"). A leitura já foi para o MCP Server Trigger do
workflow 18, num conector próprio, que responde na hora.

**Sugestão:** pôr os 7 comandos num segundo workflow com o MCP Server Trigger (um conector "n8n Maria Luísa
(comandos)", com aprovação a cada uso no app), cada um chamando o seu workflow por dentro, sem Webhook. O resultado
volta na hora, nenhum comando fica num endereço próprio e o conector "n8n Maria Luísa" passa a ser só de leitura dos
workflows (o orquestrador). Muda o ADR 0009 (o "Available in MCP" sai dos comandos), por isso é decisão do Jean com
o orquestrador.

### Q-032 — Um repositório público novo ou este mesmo

(DEC-070) Para abrir o projeto, dá para criar um repositório público genérico, sem histórico, e manter este privado
com a configuração do Jean; ou abrir este mesmo, limpando o histórico.

**Sugestão:** um repositório público novo, sem histórico, alimentado por uma exportação de mão única daqui, por PR.
Limpar o histórico daqui é arriscado, e as decisões pessoais do Jean ficariam à vista.

### Q-033 — A licença

(DEC-070) O público precisa de uma licença que deixe qualquer pessoa montar a sua.

**Sugestão:** MIT no código (SQL, workflows, scripts) e CC BY 4.0 nos documentos e nos manuais-modelo: as duas deixam
usar e mudar, pedindo só o crédito.

### Q-034 — O nome no público

(DEC-070) O público pode se chamar "Maria Luísa" ou ter um nome genérico.

**Sugestão:** "Maria Luísa", como nome de exemplo que cada pessoa troca na configuração dela.

### Q-035 — As decisões no público

(DEC-070) O histórico das DEC e das questões tem as respostas pessoais do Jean.

**Sugestão:** o público tem um resumo das decisões de desenho (o porquê de cada trava e de cada escolha), sem as
respostas pessoais e sem os números das DEC daqui; o histórico fica só aqui.

### Q-036 — Quando abrir

(DEC-070) Abrir antes ou depois de ela funcionar de verdade.

**Sugestão:** depois que a Fase 2 terminar, com a primeira missão de verdade decidida, para publicar algo testado.

### Q-037 — Contribuições de fora

(DEC-070) O público pode aceitar Issues e PRs de outras pessoas ou ficar só para leitura.

**Sugestão:** aceitar Issues e PRs, revisados pela sessão daqui e com o Merge do orquestrador, como os outros
repositórios; nada do que vem de fora entra aqui sem um PR revisado.

## Respondidas

- Q-001 → DEC-017 (a personalidade)
- Q-002 → DEC-018 (o que ela diz do Jean)
- Q-003 → DEC-019 (o que ela pode prometer)
- Q-004 → DEC-020 (sem limite fixo de envio)
- Q-005 → DEC-021 (a IA das conversas)
- Q-006 → DEC-022 (o Supabase; substituída pela DEC-067, a cópia da VPS)
- Q-007 → DEC-023 (os avisos)
- Q-008 → DEC-024 (o "Não me Ligue")
- Q-009 → DEC-025 (quanto tempo guardar)
- Q-010 → DEC-026 (o horário)
- Q-011 → DEC-027 (o chip)
- Q-012 → DEC-028 (o 6º comando)
- Q-013 → DEC-029 (os padrões da missão)
- Q-014 → DEC-030 (as fases)
- Q-015 → DEC-032 ("é pra quem?")
- Q-016 → DEC-042 (o gatilho: o primeiro SQL do Toada; substituída pela DEC-065)
- Q-017 → DEC-043 (o Projeto lê pelo Supabase só de leitura; substituída pela DEC-066)
- Q-018 → DEC-044 (os conectores no Projeto)
- Q-019 → DEC-046 (o e-mail de reserva)
- Q-020 → DEC-047 (o segredo do webhook)
- Q-021 → DEC-048 (a Evolution v2.3.8)
- Q-022 → DEC-049 (os testes com o segundo número do Jean)
- Q-023 → DEC-044 (as ferramentas de escrita liberadas)
- Q-024 → DEC-050 (os segredos em variáveis do Dokploy)
- Q-025 → DEC-051 (a OpenAI no n8n; depois, a DEC-055 deixou a OpenAI só no áudio, e a DEC-069 a fez reserva)
- Q-026 → DEC-062 (a chave do Resend pelo chat, uma vez)
- Q-027 → DEC-063 (sem retenção zero nem registro extra)
- Q-028 → DEC-058 (os segredos seguem nas variáveis, com o risco de antes)
- Q-029 → DEC-057 (as ferramentas de escrita desligadas)
- Q-030 → DEC-069 (a OpenAI de reserva quando os créditos do Claude acabam)

## Fontes

- Injeção de instruções (DEC-045), consultadas em 01/12/2026: [OWASP, LLM Prompt Injection Prevention Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/LLM_Prompt_Injection_Prevention_Cheat_Sheet.html);
  [OWASP, AI Agent Security Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/AI_Agent_Security_Cheat_Sheet.html);
  [Simon Willison, The lethal trifecta for AI agents (16/06/2025)](https://simonwillison.net/2025/Jun/16/the-lethal-trifecta/);
  [Beurer-Kellner e outros, Design Patterns for Securing LLM Agents against Prompt Injections (arXiv 2506.08837)](https://arxiv.org/abs/2506.08837).
- A Evolution (DEC-048), consultada em 01/12/2026: [as versões no GitHub](https://github.com/evolution-foundation/evolution-api/releases).
- Os modelos (DEC-056), consultados em 01/12/2026: [a página de modelos da Anthropic](https://platform.claude.com/docs/en/about-claude/models/overview),
  [os preços da OpenAI](https://developers.openai.com/api/docs/pricing) e [os planos do Claude](https://claude.com/pricing) (os créditos de API do Max).

- Lei 17.334/2021 e o "Não me Ligue" com WhatsApp e SMS (DEC-024): [Teletime, 12/03/2021](https://teletime.com.br/12/03/2021/lei-estadual-inclui-sms-e-whatsapp-em-cadastro-nao-me-ligue-do-procon-sp/)
  e [Canaltech](https://canaltech.com.br/legislacao/procon-sp-amplia-lei-e-proibe-telemarketing-por-sms-ou-whatsapp-180681/),
  consultados em 01/12/2026.
