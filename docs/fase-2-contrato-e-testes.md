# SeatLock — Fase 2: contrato da API, matriz de testes e seed

Base: `docs/dominio-e-planejamento.md`. Tudo aqui é a proposta para a fase 2 (sem autenticação real; o cliente vem do header `X-Customer-Id`, conforme D1).

## 1. Convenções do contrato

- Prefixo: `/api/v1`.
- JSON com nomes em camelCase. Datas em ISO 8601 com offset de São Paulo (ex.: `2027-03-10T20:00:00-03:00`).
- Dinheiro em centavos (`priceCents`, `totalCents`).
- Paginação: `?page=0&size=20`. A resposta usa um DTO próprio (`items`, `page`, `size`, `totalItems`) em vez de serializar o `Page` do Spring Data diretamente, para o contrato não depender da biblioteca.
- Erros em Problem Details (RFC 9457) com um campo extra `code`:

```json
{
  "type": "https://seatlock.dev/problems/seat-unavailable",
  "title": "Assento indisponível",
  "status": 409,
  "detail": "2 assentos já estão reservados ou vendidos.",
  "code": "SEAT_UNAVAILABLE",
  "seatIds": ["...", "..."]
}
```

O domínio do `type` é ilustrativo; o valor final é definido na implementação.

- Endpoints de cliente exigem `X-Customer-Id` de um usuário existente. Sem o header ou com id desconhecido: **401** (`code: UNAUTHENTICATED`).

## 2. Endpoints

### Catálogo (público)

| Método e rota | Descrição | Sucesso | Erros |
|---|---|---|---|
| `GET /events` | Eventos com sessões futuras, paginado | 200 | — |
| `GET /events/{eventId}` | Evento e suas sessões futuras | 200 | 404 `EVENT_NOT_FOUND` |
| `GET /showtimes/{showtimeId}` | Sessão, local, preço por setor e `onSale` (RN04 e RN05) | 200 | 404 `SHOWTIME_NOT_FOUND` |
| `GET /showtimes/{showtimeId}/seats` | Mapa de assentos com `status`: `AVAILABLE`, `HELD` ou `SOLD` | 200 | 404 `SHOWTIME_NOT_FOUND` |

`SOLD` vem dos tickets (Postgres) e `HELD` vem das travas (Redis).

### Pedidos (cliente)

**`POST /orders`**: cria pedido PENDING.

Requisição:
```json
{ "showtimeId": "uuid", "seatIds": ["uuid", "uuid"] }
```

Resposta 201 (header `Location: /api/v1/orders/{id}`):
```json
{
  "id": "uuid",
  "status": "PENDING",
  "showtimeId": "uuid",
  "items": [{ "seatId": "uuid", "sector": "Plateia", "row": "A", "number": 3, "priceCents": 12000 }],
  "totalCents": 24000,
  "createdAt": "...",
  "expiresAt": "..."
}
```

Ordem das validações (das mais baratas às mais caras, e o Redis por último, para não travar assentos de um pedido que vai falhar):

| # | Verificação | Erro |
|---|---|---|
| 1 | Corpo válido: `seatIds` com 1 a 6 itens, sem repetidos (RN02) | 422 `INVALID_SEAT_SELECTION` |
| 2 | Sessão existe | 404 `SHOWTIME_NOT_FOUND` |
| 3 | Sessão futura e com preço em todos os setores (RN04, RN05) | 422 `SHOWTIME_NOT_ON_SALE` |
| 4 | Assentos pertencem ao local da sessão (RN03) | 422 `SEAT_NOT_IN_VENUE` |
| 5 | Cliente não tem pedido pendente na sessão (RN14) | 409 `PENDING_ORDER_EXISTS` |
| 6 | Confirmados + novos ≤ 6 (RN15) | 422 `SEAT_LIMIT_EXCEEDED` |
| 7 | Nenhum assento vendido (RN10) | 409 `SEAT_UNAVAILABLE` |
| 8 | Trava tudo-ou-nada no Redis (RN07) | 409 `SEAT_UNAVAILABLE` |
| 9 | Grava o pedido. Se o índice da RN14 recusar (corrida), libera as travas | 409 `PENDING_ORDER_EXISTS` |

**`GET /orders?status=PENDING`**: pedidos do próprio cliente, paginado; `status` opcional. 200.

**`GET /orders/{orderId}`**: pedido do próprio cliente, com os tickets se estiver confirmado. 200 ou 404 `ORDER_NOT_FOUND` (também para pedido de outro cliente, RN13).

**`POST /orders/{orderId}/payment`**: pagamento simulado, sempre aprovado (recusa está fora do escopo). Confirma o pedido e cria os tickets (RN09).
- 200 com o pedido CONFIRMED e os tickets.
- 404 `ORDER_NOT_FOUND`
- 409 `ORDER_EXPIRED` (o pedido passa a EXPIRED, RN08)
- 409 `INVALID_ORDER_TRANSITION` (ex.: já confirmado ou cancelado)

**`POST /orders/{orderId}/cancellation`**: cancela o pedido pendente e libera as travas (RN11).
- 200 com o pedido CANCELLED.
- 404 `ORDER_NOT_FOUND`
- 409 `INVALID_ORDER_TRANSITION`

Pagamento e cancelamento são `POST` em sub-recursos porque são ações com efeito colateral (criar tickets, liberar travas), e não uma edição livre do campo `status`. Um `PATCH { "status": "CONFIRMED" }` deixaria o cliente sugerir qualquer transição.

### Ingressos (cliente)

**`GET /tickets?showtimeId=`**: ingressos do próprio cliente, paginado. 200.

### Job de expiração

- Roda periodicamente (intervalo inicial sugerido: 1 min, configurável) e marca como EXPIRED os pedidos PENDING com `expires_at` vencido, liberando as travas.
- O intervalo não afeta a correção: o TTL do Redis libera os assentos sozinho, e o pagamento confere `expires_at`. O job só mantém o status no banco coerente.

## 3. Matriz de regras × testes

Níveis:
- **U**: unitário do domínio (JUnit puro, sem Spring)
- **S**: unitário do caso de uso, com `SeatHold` e repositórios falsos
- **I**: integração com Testcontainers (Postgres e Redis reais) via HTTP
- **C**: concorrência (várias threads ao mesmo tempo, Testcontainers)
- **A**: arquitetura (Spring Modulith)
- **E**: E2E com Playwright (fase 6)

| Regra | Cenários | Níveis |
|---|---|---|
| RN01 | pedido criado com cliente e sessão corretos | U, I |
| RN02 | 0 assentos, 7 assentos e assento repetido → 422 | U, I |
| RN03 | assento de outro local → 422 | S, I |
| RN04 | sessão passada → 422; sessão começando exatamente agora (limite) → 422 | U (com `Clock`), I |
| RN05 | sessão sem preço em um setor → `onSale: false` e criação recusada | I |
| RN06 | preço muda depois da criação → total do pedido não muda | I |
| RN07 | tudo ou nada (1 assento ocupado num pedido de 3 → nenhum travado); TTL expira e libera; outro pedido não consegue liberar a trava alheia | I (Redis real) |
| RN07 | 10 clientes disputando o mesmo assento → exatamente 1 consegue | C |
| RN08 | pagar após `expires_at` → 409 e pedido EXPIRED; job expira pendentes vencidos | U, I |
| RN09 | após o pagamento existem os tickets; se a criação de ticket falhar, o pedido continua PENDING (rollback) | I |
| RN10 | inserção direta de ticket duplicado → violação da constraint | I |
| RN11 | cancelar pendente → CANCELLED e assentos voltam a `AVAILABLE`; cancelar confirmado → 409 | U, I |
| RN13 | buscar pedido de outro cliente → 404 | I |
| RN14 | segundo pedido com o primeiro pendente → 409; dois pedidos simultâneos do mesmo cliente → um 201 e um 409 | I, C |
| RN15 | 4 confirmados + 3 novos → 422; 4 confirmados + 2 novos → 201; cancelados e expirados não contam | S, I |
| Estados | todas as transições válidas e inválidas da tabela de estados (teste parametrizado) | U |
| Módulos | nenhum módulo acessa o interno de outro | A |
| RN12 | fase 5 | — |
| RN13 (admin) | fase 3 | — |

## 4. Dados de seed (dev e teste)

| Item | Conteúdo |
|---|---|
| Local | "Arena Demo" (fictício) |
| Setores | Plateia (3 fileiras A–C × 5 assentos = 15) e Camarote (1 fileira × 5 = 5); total 20 |
| Evento | "Show de Demonstração" |
| Sessão à venda | daqui a 30 dias, com preço nos dois setores |
| Sessão sem preço completo | daqui a 30 dias, só a Plateia com preço (RN05) |
| Sessão passada | há 1 dia (RN04) |
| Usuários | 2 clientes e 1 admin, com UUIDs fixos para usar no header |

As datas das sessões são relativas ao momento da carga (`now() + interval '30 days'` no Postgres). Assim o seed não "envelhece" e a sessão futura nunca vira passada.

## 5. Pendências deste documento

- **[pendente]** Valor final do `type` nos Problem Details.
- **[pendente]** Intervalo definitivo do job de expiração.
- **[pendente]** Erro do `POST /orders/{orderId}/payment` quando a constraint `UNIQUE (showtime_id, seat_id)` recusa o ingresso (cenário em que o Redis perdeu as travas e outro cliente já comprou o assento). Decidir o código HTTP, o `code` e o que acontece com o pedido (continua PENDING após o rollback ou é cancelado).
- **[pendente]** Resposta do `POST /orders` quando o Redis está fora do ar e a trava não pode ser feita (provavelmente 503, sem criar o pedido). Decidir o `code` e incluir na matriz de testes.
 
