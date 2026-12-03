#!/usr/bin/env bash
# Plants the N+1 starter project for challenge 01-fix-the-n-plus-one.
# Idempotent — re-running regenerates source files but preserves .m2 cache.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/01-fix-the-n-plus-one"
mkdir -p "$WORK/src/main/java/com/dojo/orders"
mkdir -p "$WORK/src/main/resources"
mkdir -p "$WORK/src/test/java/com/dojo/orders"

# ── pom.xml ───────────────────────────────────────────────────────────────────
cat > "$WORK/pom.xml" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 https://maven.apache.org/xsd/maven-4.0.0.xsd">
  <modelVersion>4.0.0</modelVersion>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.2.0</version>
  </parent>
  <groupId>com.dojo</groupId>
  <artifactId>fix-the-n-plus-one</artifactId>
  <version>0.0.1-SNAPSHOT</version>
  <properties>
    <java.version>21</java.version>
  </properties>
  <dependencies>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-data-jpa</artifactId>
    </dependency>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-web</artifactId>
    </dependency>
    <dependency>
      <groupId>com.h2database</groupId>
      <artifactId>h2</artifactId>
      <scope>runtime</scope>
    </dependency>
    <dependency>
      <groupId>net.ttddyy</groupId>
      <artifactId>datasource-proxy</artifactId>
      <version>1.10</version>
      <scope>test</scope>
    </dependency>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-test</artifactId>
      <scope>test</scope>
    </dependency>
  </dependencies>
  <build>
    <plugins>
      <plugin>
        <groupId>org.springframework.boot</groupId>
        <artifactId>spring-boot-maven-plugin</artifactId>
      </plugin>
    </plugins>
  </build>
</project>
EOF

# ── OrdersApplication.java ────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/orders/OrdersApplication.java" << 'EOF'
package com.dojo.orders;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class OrdersApplication {
    public static void main(String[] args) {
        SpringApplication.run(OrdersApplication.class, args);
    }
}
EOF

# ── Order.java ────────────────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/orders/Order.java" << 'EOF'
package com.dojo.orders;

import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.OneToMany;
import jakarta.persistence.Table;
import java.util.ArrayList;
import java.util.List;

@Entity
@Table(name = "orders")
public class Order {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    private String customer;

    @OneToMany(mappedBy = "order", fetch = FetchType.LAZY)
    private List<LineItem> lineItems = new ArrayList<>();

    public Long getId() { return id; }
    public void setId(Long id) { this.id = id; }
    public String getCustomer() { return customer; }
    public void setCustomer(String customer) { this.customer = customer; }
    public List<LineItem> getLineItems() { return lineItems; }
    public void setLineItems(List<LineItem> lineItems) { this.lineItems = lineItems; }
}
EOF

# ── LineItem.java ─────────────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/orders/LineItem.java" << 'EOF'
package com.dojo.orders;

import com.fasterxml.jackson.annotation.JsonIgnore;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;

@Entity
@Table(name = "line_items")
public class LineItem {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    private String productName;
    private int quantity;

    @JsonIgnore
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "order_id")
    private Order order;

    public Long getId() { return id; }
    public void setId(Long id) { this.id = id; }
    public String getProductName() { return productName; }
    public void setProductName(String productName) { this.productName = productName; }
    public int getQuantity() { return quantity; }
    public void setQuantity(int quantity) { this.quantity = quantity; }
    public Order getOrder() { return order; }
    public void setOrder(Order order) { this.order = order; }
}
EOF

# ── OrderRepository.java — intentionally has NO @EntityGraph ─────────────────
cat > "$WORK/src/main/java/com/dojo/orders/OrderRepository.java" << 'EOF'
package com.dojo.orders;

import org.springframework.data.jpa.repository.JpaRepository;

// YOUR CODE HERE: add @EntityGraph(attributePaths = {"lineItems"}) on an
// overridden findAll(), or add a @Query with JOIN FETCH, to eliminate the N+1.
public interface OrderRepository extends JpaRepository<Order, Long> {
}
EOF

# ── LineItemRepository.java ──────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/orders/LineItemRepository.java" << 'EOF'
package com.dojo.orders;

import org.springframework.data.jpa.repository.JpaRepository;

public interface LineItemRepository extends JpaRepository<LineItem, Long> {
}
EOF

# ── OrderController.java ──────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/orders/OrderController.java" << 'EOF'
package com.dojo.orders;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import java.util.List;
import java.util.stream.Collectors;

@RestController
@RequestMapping("/orders")
public class OrderController {

    private final OrderRepository orderRepository;

    public OrderController(OrderRepository orderRepository) {
        this.orderRepository = orderRepository;
    }

    @GetMapping
    public List<OrderDto> getOrders() {
        // findAll() with LAZY lineItems → N+1: 1 query for orders + N queries for line items
        return orderRepository.findAll().stream()
                .map(o -> new OrderDto(o.getId(), o.getCustomer(),
                        o.getLineItems().stream()
                                .map(li -> new LineItemDto(li.getId(), li.getProductName(), li.getQuantity()))
                                .collect(Collectors.toList())))
                .collect(Collectors.toList());
    }

    public record OrderDto(Long id, String customer, List<LineItemDto> lineItems) {}
    public record LineItemDto(Long id, String productName, int quantity) {}
}
EOF

# ── application.properties ────────────────────────────────────────────────────
cat > "$WORK/src/main/resources/application.properties" << 'EOF'
spring.datasource.url=jdbc:h2:mem:ordersdb;DB_CLOSE_DELAY=-1
spring.datasource.driver-class-name=org.h2.Driver
spring.datasource.username=sa
spring.datasource.password=
spring.jpa.show-sql=true
spring.jpa.hibernate.ddl-auto=create-drop
spring.jpa.defer-datasource-initialization=true
spring.sql.init.mode=always
EOF

# ── data.sql ──────────────────────────────────────────────────────────────────
cat > "$WORK/src/main/resources/data.sql" << 'EOF'
INSERT INTO orders (customer) VALUES ('Alice');
INSERT INTO orders (customer) VALUES ('Bob');
INSERT INTO orders (customer) VALUES ('Carol');
INSERT INTO orders (customer) VALUES ('Dave');
INSERT INTO orders (customer) VALUES ('Eve');

INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Widget A', 2, 1);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Widget B', 1, 1);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Widget C', 3, 1);

INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Gadget X', 1, 2);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Gadget Y', 4, 2);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Gadget Z', 2, 2);

INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Doohickey A', 1, 3);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Doohickey B', 5, 3);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Doohickey C', 2, 3);

INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Thing 1', 3, 4);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Thing 2', 1, 4);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Thing 3', 7, 4);

INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Gizmo P', 2, 5);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Gizmo Q', 1, 5);
INSERT INTO line_items (product_name, quantity, order_id) VALUES ('Gizmo R', 4, 5);
EOF

# ── Print next steps ──────────────────────────────────────────────────────────
echo ""
echo "Work directory : $WORK"
echo ""
echo "Task           : Open OrderRepository.java and add @EntityGraph or @Query"
echo "                 to eliminate the N+1 query pattern."
echo ""
echo "Hint           : Enable SQL logging is already on (spring.jpa.show-sql=true)"
echo "                 Run the app and hit GET /orders to count the queries."
echo ""
echo "  cd $WORK && mvn spring-boot:run &"
echo "  sleep 8 && curl -s http://localhost:8080/orders | python3 -m json.tool"
echo ""
echo "Verify + flag  : bash courses/course-41-java-spring-boot/challenges/01-fix-the-n-plus-one/verify.sh"
