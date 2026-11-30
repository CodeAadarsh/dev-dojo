#!/usr/bin/env bash
# Verifier for 01-fix-the-n-plus-one.
# Injects a hidden test that counts DB queries via datasource-proxy.
# Prints flag only when query count <= 3 for 5 orders with 3 line items each.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-41/01-fix-the-n-plus-one"
HIDDEN_TEST="$WORK/src/test/java/com/dojo/orders/VerifyN1Test.java"
FLAG='KUBE{join_fetch_defeats_n_plus_one}'

fail() { echo "FAIL: $1"; exit 1; }

command -v mvn >/dev/null 2>&1 || fail "Maven not found. Install Maven first (https://maven.apache.org/install.html)."
[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first."
[ -f "$WORK/src/main/java/com/dojo/orders/OrderRepository.java" ] || fail "OrderRepository.java not found — run setup.sh first."

trap 'rm -f "$HIDDEN_TEST"' EXIT

cat > "$HIDDEN_TEST" << 'TESTEOF'
package com.dojo.orders;

import net.ttddyy.dsproxy.QueryCountHolder;
import net.ttddyy.dsproxy.support.ProxyDataSourceBuilder;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;
import org.springframework.http.ResponseEntity;

import javax.sql.DataSource;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class VerifyN1Test {

    @LocalServerPort
    int port;

    @Autowired
    TestRestTemplate restTemplate;

    @Autowired
    OrderRepository orderRepository;

    @Autowired
    LineItemRepository lineItemRepository;

    @TestConfiguration
    static class ProxyConfig {
        @Bean
        @Primary
        DataSource proxyDataSource(DataSource actual) {
            return ProxyDataSourceBuilder.create(actual)
                    .countQuery()
                    .build();
        }
    }

    @BeforeEach
    void seed() {
        lineItemRepository.deleteAll();
        orderRepository.deleteAll();
        for (int i = 1; i <= 5; i++) {
            Order o = new Order();
            o.setCustomer("Customer " + i);
            Order saved = orderRepository.save(o);
            for (int j = 1; j <= 3; j++) {
                LineItem li = new LineItem();
                li.setProductName("Product " + i + "-" + j);
                li.setQuantity(j);
                li.setOrder(saved);
                lineItemRepository.save(li);
            }
        }
        QueryCountHolder.clear();
    }

    @SuppressWarnings("unchecked")
    @Test
    void queryCountMustBeLowAndAllDataReturned() {
        ResponseEntity<List> resp = restTemplate.getForEntity(
                "http://localhost:" + port + "/orders", List.class);

        long queryCount = QueryCountHolder.getGrandTotal().getSelect();

        assertThat(resp.getStatusCode().value())
                .as("GET /orders must return 200")
                .isEqualTo(200);
        assertThat(resp.getBody())
                .as("Response must contain 5 orders")
                .hasSize(5);

        List<Map<String, Object>> orders = (List<Map<String, Object>>) resp.getBody();
        for (Map<String, Object> order : orders) {
            List<?> lineItems = (List<?>) order.get("lineItems");
            assertThat(lineItems)
                    .as("Each order must have 3 line items in the response")
                    .hasSize(3);
        }

        assertThat(queryCount)
                .as("N+1 detected: query count was " + queryCount +
                    " but must be <= 3 (fix with @EntityGraph or JOIN FETCH)")
                .isLessThanOrEqualTo(3);
    }
}
TESTEOF

cd "$WORK"
echo "Running N+1 verifier test..."
if mvn -q test -Dtest=VerifyN1Test 2>&1; then
    echo ""
    echo "All checks passed. Submit this flag in the platform:"
    echo ""
    echo "    $FLAG"
else
    fail "One or more checks failed — fix your implementation and retry."
fi
