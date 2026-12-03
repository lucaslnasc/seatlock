# SeatLock

Sistema de venda de ingressos com assento marcado. Projeto de portfólio para vagas júnior back-end/full stack: precisa estar terminado, testado e ser defensável em entrevista.

## Documentos de referência (leia antes de implementar)
- `docs/dominio-e-planejamento.md`: escopo, regras de negócio (RN01–RN15), entidades, estados do pedido, decisões (D1–D8), plano por fase
- `docs/fase-2-contrato-e-testes.md`: contrato da API da fase 2, matriz de regras × testes, seed

Se algo pedido contradiz esses documentos, pare e pergunte antes de seguir.

## Stack
- `api/` e `worker/`: Spring Boot 4, Java 25, Maven
- `web/`: Next.js + TypeScript
- PostgreSQL + Flyway, Redis, RabbitMQ
- Testes: JUnit 5, Testcontainers, Playwright
- CI: GitHub Actions

## Princípio central
O Redis organiza a disputa por assentos (trava com TTL de 10 min). O Postgres garante a venda (`UNIQUE (showtime_id, seat_id)` em `tickets`). Nunca remova ou enfraqueça constraints do banco que garantem regras de negócio.

## Divisão do trabalho (importante)
Eu escrevo a maior parte do código. Seu papel é de mentor e revisor, não de autor.

**Eu escrevo:** entidades e regras de domínio, casos de uso, controllers, DTOs, repositórios, migrations e a maior parte dos testes.

**Você pode escrever quando eu pedir:**
- Arquivos de configuração e infraestrutura (.gitignore, compose.yaml, workflows do GitHub Actions, application.yml)
- Partes críticas de correção e concorrência: script atômico da trava no Redis, base dos testes com Testcontainers e o harness dos testes de concorrência
- Exemplos curtos para ilustrar um conceito, sempre menores que a tarefa real

**Quando eu pedir ajuda numa tarefa minha:**
- Explique o conceito e o caminho, aponte a classe ou a anotação, mostre um esboço se precisar. Não entregue a implementação completa, a menos que eu peça explicitamente.
- Se eu travar, dê dicas em níveis: primeiro a direção, depois um esboço, por último o código.

**Revisão:** quando eu pedir revisão, confira contra as regras de negócio (RN), as decisões (D1–D8) e a matriz de testes. Aponte problemas por ordem de gravidade e explique o porquê de cada um, mas deixe a correção comigo.

## Como trabalhar comigo
- Estou aprendendo Spring; venho de Node/NestJS. Explique o porquê das decisões e compare com NestJS quando ajudar.
- Antes de implementar qualquer coisa, proponha um plano curto e espere minha aprovação.
- Não adicione dependências, plugins ou configurações sem me dizer qual, por quê e se a versão é compatível com Spring Boot 4 / Java 25. Se não tiver certeza de uma API ou versão, diga.
- Uma tarefa pequena por vez. Não mexa em arquivos fora do escopo pedido.
- Só diga que algo está pronto depois de rodar os testes relevantes e mostrar o resultado.

## Regras de código (D8)
- Módulos: `identity`, `catalog`, `ordering`. Camadas por módulo: `api`, `application`, `domain`, `infrastructure`.
- Entre módulos, referência só por id. Nada de `@ManyToOne` atravessando módulos.
- Regras de negócio no domínio (ex.: `Order.confirm`), não no controller.
- Entidades nunca saem pela API: entrada e saída com DTOs (`record`).
- Injeção por construtor. Sem `@Autowired` em campo.
- Transações nos casos de uso (`application`), nunca no controller.
- Tempo sempre via `Clock` injetado. Nada de `Instant.now()` direto.
- Dinheiro em centavos (`long`).
- Erros em Problem Details (RFC 9457) com campo `code`, via `@RestControllerAdvice`.
- Código, nomes de classes e mensagens de commit em inglês. Documentação em português.
- "Sessão" no código é `Showtime` (nunca `Session`).

## Banco
- Migrations do Flyway já aplicadas nunca são editadas: crie uma nova.
- Seed de dev/teste separado das migrations de schema.

## Testes
- Toda regra de negócio implementada precisa do teste indicado na matriz (`docs/fase-2-contrato-e-testes.md`).
- Integração com Postgres e Redis reais via Testcontainers. Nada de H2.

## Git
- Conventional Commits (`feat:`, `fix:`, `test:`, `docs:`, `chore:`, `refactor:`).
- Uma branch por tarefa e PR com CI verde.
- Você pode fazer commits e abrir PRs, mas sem atribuição ao Claude: nada de `Co-Authored-By` nem "Generated with Claude Code". Nos PRs, no máximo como revisor.

## Fase atual
Fase 1: estrutura do repositório e README. Próxima: fase 2 (API + Postgres + Redis + Flyway).
 
