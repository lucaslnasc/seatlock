# SeatLock — Domínio e planejamento

Status: base do domínio fechada em 02/12/2026. O contrato da API e a matriz de testes da fase 2 estão em `docs/fase-2-contrato-e-testes.md`.

## 1. Escopo

Sistema de venda de ingressos com assento marcado. O cliente escolhe uma sessão, seleciona assentos, que ficam reservados por 10 minutos, paga (pagamento simulado) e recebe os ingressos por e-mail.

**Dentro do escopo**
- Catálogo: locais, setores, assentos, eventos, sessões e preço por setor
- Pedido com reserva temporária, confirmação, cancelamento e expiração
- Emissão de ingresso e e-mail fora da requisição (worker)
- Autenticação com perfis de cliente e admin

**Fora do escopo (por enquanto)**
- Gateway de pagamento real e pagamento recusado
- Reembolso / cancelamento de pedido confirmado
- Meia-entrada, cupons, taxas
- Transferência de ingresso entre usuários
- Fila virtual para eventos com muita procura

## 2. Princípio central

**O Redis organiza a disputa e o Postgres garante a venda.**

- A trava com TTL no Redis segura o assento por 10 min e responde rápido a quem tenta pegar o mesmo lugar. É uma questão de experiência do usuário.
- A constraint `UNIQUE (showtime_id, seat_id)` na tabela `tickets` é a garantia final contra venda duplicada. Ela continua valendo se o Redis cair, reiniciar ou se um TTL vencer durante o pagamento.

## 3. Regras de negócio

| # | Regra |
|---|---|
| RN01 | Um pedido pertence a um único cliente e a uma única sessão. |
| RN02 | Cada pedido tem de 1 a **6** assentos, sem assentos repetidos. |
| RN03 | Os assentos precisam pertencer ao local da sessão. |
| RN04 | Só dá para comprar em sessões futuras. As vendas encerram no horário de início da sessão. |
| RN05 | O preço vem do setor do assento naquela sessão (`showtime_prices`). Uma sessão só fica à venda quando todos os setores do local têm preço. |
| RN06 | O preço é copiado para o item do pedido no momento da criação e não muda depois. |
| RN07 | Ao criar o pedido, todos os assentos são travados no Redis por 10 min, no esquema tudo ou nada. Se algum já estiver travado ou vendido, nenhum fica travado e o pedido não é criado. Uma trava só pode ser liberada pelo pedido que a criou. |
| RN08 | O pedido pendente expira em 10 min (`expires_at`). Depois disso, não pode ser confirmado. |
| RN09 | Na confirmação, os ingressos são criados na mesma transação que a mudança de status. |
| RN10 | Um assento tem no máximo um ingresso por sessão (constraint no banco). |
| RN11 | Cancelamento só vale para pedido pendente e libera as travas. |
| RN12 | O e-mail e o arquivo do ingresso são gerados pelo worker a partir do evento `pedido.confirmado`. O processamento precisa ser idempotente, porque a mensagem pode chegar repetida. |
| RN13 | Um cliente só vê os próprios pedidos e ingressos. Só o admin mantém o catálogo. |
| RN14 | Um cliente só pode ter **1 pedido PENDING por sessão**. Impede que o limite seja burlado com vários pedidos abertos e cobre o duplo clique em "comprar". |
| RN15 | Um cliente pode ter no máximo **6 assentos por sessão**, somando os pedidos CONFIRMED e o pedido novo. Pedidos CANCELLED e EXPIRED não contam. (Referência: o app da Cinemark limita a 8; o SeatLock usa 6.) |

**Por que a RN15 não tem condição de corrida:** a soma é verificada na criação do pedido. Como a RN14 só permite um pedido pendente por cliente e sessão, nenhum outro pedido desse cliente pode ser confirmado entre a verificação e a confirmação. A RN14 é o que torna a RN15 segura.

## 4. Módulos e entidades

Monólito modular. **Entre módulos, a referência é só por id**, sem `@ManyToOne` atravessando a fronteira. Dentro de um módulo, o relacionamento JPA é normal. As fronteiras são verificadas por teste com o Spring Modulith (D6).

### Glossário (código em inglês)
| Termo no domínio | No código |
|---|---|
| Local | `Venue` |
| Setor | `Sector` |
| Assento | `Seat` |
| Evento | `Event` |
| Sessão | `Showtime` |
| Preço da sessão por setor | `ShowtimePrice` |
| Pedido / item | `Order` / `OrderItem` |
| Ingresso | `Ticket` |
| Trava de assento | `SeatHold` |

"Sessão" vira `Showtime`, e não `Session`, porque `Session` colide com a sessão HTTP e com a `Session` do Hibernate. Isso gera confusão de import e de leitura.

### identity
| Tabela | Campos | Restrições |
|---|---|---|
| `users` | id (UUID), name, email, password_hash, role (`CUSTOMER`/`ADMIN`), created_at | `UNIQUE(email)` |

### catalog
| Tabela | Campos | Restrições |
|---|---|---|
| `venues` | id, name, city | |
| `sectors` | id, venue_id, name | `UNIQUE(venue_id, name)` |
| `seats` | id, sector_id, row_label, number | `UNIQUE(sector_id, row_label, number)` |
| `events` | id, title, description | |
| `showtimes` | id, event_id, venue_id, starts_at (`timestamptz`) | |
| `showtime_prices` | showtime_id, sector_id, price_cents | PK `(showtime_id, sector_id)`, `price_cents > 0` |

### ordering
| Tabela | Campos | Restrições |
|---|---|---|
| `orders` | id (UUID), customer_id, showtime_id, status, total_cents, created_at, expires_at, confirmed_at, version | índice em `(status, expires_at)` para o job de expiração; **índice único parcial `(customer_id, showtime_id) WHERE status = 'PENDING'`** (RN14) |
| `order_items` | id, order_id, seat_id, price_cents | `UNIQUE(order_id, seat_id)` |
| `tickets` | id, order_item_id, showtime_id, seat_id, code, issued_at | **`UNIQUE(showtime_id, seat_id)`**, `UNIQUE(order_item_id)`, `UNIQUE(code)` |

Decisões de modelagem:
- **O assento não tem status.** Um assento está disponível quando não tem ingresso na sessão e não tem trava no Redis. Assim não existe uma segunda fonte da verdade para sincronizar.
- **Dinheiro em centavos (`long`)**, para não ter erro de arredondamento.
- **`version` em `orders`** (lock otimista) resolve a corrida entre "cliente pagando" e "job expirando" o mesmo pedido.
- **RN10 e RN14 também são garantidas pelo banco.** A validação no código dá a mensagem amigável e o banco garante a regra sob concorrência.

## 5. Máquina de estados do pedido

```
 criar ──► PENDING ──pagar (antes de expires_at)──► CONFIRMED (final)
              │  │
   cancelar   │  │  passou expires_at
              ▼  ▼
       CANCELLED  EXPIRED          (finais; liberam as travas)
```

| De | Para | Gatilho | Efeitos |
|---|---|---|---|
| — | PENDING | cliente cria o pedido | trava os assentos no Redis, `expires_at = agora + 10 min` |
| PENDING | CONFIRMED | pagamento simulado | cria os tickets, grava `confirmed_at`, publica `pedido.confirmado` |
| PENDING | CANCELLED | cliente cancela | libera as travas |
| PENDING | EXPIRED | job agendado, ou a confirmação percebe que venceu | libera as travas |

Qualquer outra transição é inválida. As transições ficam como métodos da entidade `Order` (`confirm`, `cancel`, `expire`), que validam o estado atual. O horário vem de um `Clock` injetado, para os testes controlarem o tempo.

## 6. Casos de uso

| Ator | Caso de uso |
|---|---|
| Visitante | Listar eventos e sessões; ver o mapa de assentos com a disponibilidade |
| Cliente | Cadastrar-se e entrar; criar pedido; pagar; cancelar; listar os próprios pedidos e ingressos |
| Admin | Manter locais, setores, assentos, eventos, sessões e preços |
| Sistema (API) | Expirar pedidos vencidos |
| Sistema (worker) | Gerar o ingresso e enviar o e-mail ao receber `pedido.confirmado` |

## 7. Erros de negócio

Formato: Problem Details (RFC 9457), com um campo `code` estável para o front tratar cada caso. Critério:
- **409 Conflict**: o pedido é válido, mas conflita com o estado atual de algo (assento ocupado, pedido pendente, transição inválida).
- **422 Unprocessable Entity**: o pedido viola uma regra independentemente do estado (limites, assento de outro local, vendas encerradas).

A lista completa por endpoint está no contrato da fase 2.

## 8. Decisões

**D1. Identificação do cliente antes da autenticação**
- Na fase 2, a API identifica o cliente por um header provisório (`X-Customer-Id`) que aponta para usuários de seed.
- O código de pedido **nunca lê o header diretamente**. Ele pede o usuário atual à interface `CurrentUser`. Na fase 2 a implementação lê o header; na fase 3 passa a ler o JWT. Controllers e services de pedido não mudam.
- O header só funciona no perfil de desenvolvimento e é removido na fase 3.

**D2. Catálogo por seed até a fase 3**
- Na fase 2, o catálogo entra por dados de seed, separados das migrations de schema e carregados só em dev e teste (ideia: `spring.flyway.locations` por perfil; confirmar a configuração na fase 2).
- Os endpoints de admin entram na fase 3, já protegidos pelo perfil ADMIN.

**D3. Redis desde a fase 2, atrás de uma interface**
- A trava de assentos (RN07) usa o Redis de verdade desde a fase 2.
- O service de pedido depende da interface `SeatHold`: implementação falsa nos testes unitários, Redis real (Testcontainers) nos de integração.
- A atomicidade da trava de vários assentos provavelmente usa um script Lua executado pelo Spring Data Redis. Confirmar a API na implementação.

**D4. Datas e fuso**
- O banco guarda instantes (`timestamptz`). A API recebe e exibe datas no fuso `America/Sao_Paulo`.

**D5. Repositório e build**
- Monorepo: `api/`, `worker/`, `web/`, `infra/`, `docs/` (com `docs/adr/`). Maven no `api/` e no `worker/`. Conventional Commits.

**D6. Fronteiras dos módulos com Spring Modulith**
- Spring Modulith 2.x (base Spring Boot 4). Versão exata definida pelo start.spring.io. No começo, só o teste de verificação dos módulos.

**D7. CI e ambiente local desde a fase 2**
- CI mínimo no GitHub Actions e `compose.yaml` com Postgres e Redis já na fase 2. A fase 7 fica com o Compose completo e o pipeline completo. Docker Desktop necessário desde a fase 2.

**D8. Boas práticas de programação e arquitetura**

"Boas práticas" só ajudam se forem verificáveis, então cada uma abaixo vira algo que dá para conferir no código, no teste ou no CI.

*Estrutura*
- Cada módulo (`identity`, `catalog`, `ordering`) tem as camadas `api` (controllers e DTOs), `application` (casos de uso e transações), `domain` (entidades, regras e interfaces como `SeatHold`) e `infrastructure` (Redis, adaptadores). Equivale aos módulos do NestJS, mas com a separação de camadas explícita.
- Um módulo só expõe o que outro precisa. O resto fica interno, e o teste do Modulith quebra se alguém acessar.
- Escolha pragmática registrada: as entidades JPA são o modelo de domínio (com comportamento, não só getters/setters). Separar domínio e persistência em classes diferentes dobraria o código sem ganho real neste tamanho de projeto. É um trade-off que dá para defender na entrevista.

*Código*
- Regras de negócio ficam no domínio (`Order.confirm`), não no controller. O controller só traduz HTTP.
- Entidades nunca saem pela API. Entrada e saída usam DTOs (`record`).
- Validação de formato (Bean Validation) na borda; validação de regra no domínio/aplicação.
- Injeção por construtor, sem `@Autowired` em campo. Dependências explícitas facilitam o teste.
- Tratamento de erro centralizado (`@RestControllerAdvice` → Problem Details). Exceções de domínio com nome de negócio (`SeatUnavailableException`), não genéricas.
- Transação no caso de uso (`application`), nunca no controller.
- Tempo via `Clock` injetado; nada de `Instant.now()` espalhado.

*Processo*
- Toda mudança entra por branch e PR com CI verde, mesmo trabalhando sozinho.
- Toda regra de negócio tem pelo menos um teste ligado a ela na matriz de testes.
- Decisões relevantes viram ADR em `docs/adr/`.
- **[pendente, fase 2]** Formatador e análise estática: escolher a ferramenta na criação do projeto (ex.: Spotless para formatação). Confirmar compatibilidade com Java 25 antes de adotar.

## 9. Plano por fase ("pronto quando")

| Fase | Pronto quando |
|---|---|
| 1. Domínio e README | este documento revisado; contrato da API e matriz de testes da fase 2; README com visão, decisões e diagramas |
| 2. API + Postgres + Redis + Flyway | migrations de todas as tabelas; seed de dev/teste separado; endpoints de leitura do catálogo e de pedido; `CurrentUser` via header; trava de assentos no Redis; todos os testes da matriz da fase 2 passando; teste de módulos do Modulith; CI mínimo verde |
| 3. Autenticação | cadastro e login com JWT; `CurrentUser` lendo o token e header removido; perfis CUSTOMER/ADMIN aplicados; endpoints de admin do catálogo; RN13 testada |
| 4. Redis: cache e concorrência | cache do catálogo e do mapa de assentos com invalidação correta; teste de carga concorrente |
| 5. RabbitMQ + worker | evento publicado na confirmação; worker idempotente; decisão sobre outbox registrada |
| 6. Front + E2E | fluxo escolher assento → pagar → ver ingresso, coberto com Playwright |
| 7. Docker Compose + CI | o sistema inteiro sobe com um comando; pipeline completo |
| 8. Kubernetes | manifests rodando no cluster local do Docker Desktop |
| 9. Observabilidade | opcional |

## 10. Pendências

- **[pendente, fase 2]** Formatador e análise estática (D8).
- **[pendente, fase 5]** Dual write entre banco e fila: adotar *transactional outbox* (possivelmente com o registro de eventos do Spring Modulith) ou documentar como limitação.
- **[pendente, fase 5]** Formato do `code` do ingresso e o que o worker gera (PDF, QR ou só o código no e-mail).
