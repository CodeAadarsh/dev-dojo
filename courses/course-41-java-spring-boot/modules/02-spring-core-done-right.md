# Spring Core Done Right

Netflix's microservice platform runs thousands of Spring ApplicationContext instances; every proxy misconfiguration or lifecycle misunderstanding in a shared library propagates to hundreds of dependent services simultaneously. A `@Transactional` self-invocation bug in a payment-ledger service silently skipped transaction boundaries for three weeks before a reconciliation job detected a balance discrepancy — the proxy was bypassed, the method ran, but the database writes were never committed as a unit.

This module covers the internals that separate a Spring user from a Spring expert: how the DI container actually instantiates and wires beans, when and how proxies are created, and the exact mechanics of `@Transactional` including the propagation levels and rollback rules that bite engineers in production.

---

## 1. DI Container Internals

**`BeanFactory` vs `ApplicationContext`:** `BeanFactory` is the raw container — lazy, minimal, creates beans on first `getBean()`. `ApplicationContext` extends `BeanFactory` and adds event publishing, i18n, AOP auto-proxying, and eager singleton instantiation at startup. In Spring Boot you always use `ApplicationContext`.

**`BeanDefinition`:** Spring's internal representation of a bean before it is instantiated. Contains class name, scope, constructor args, property values, init/destroy method names, lazy-init flag, and autowire mode. `BeanDefinitionRegistryPostProcessor` lets you register new definitions programmatically before the container instantiates anything.

**Singleton vs prototype:** Singleton beans are instantiated once and stored in the container's singleton cache. Prototype beans are created fresh on every `getBean()` call — the container does not manage their lifecycle after creation (destroy methods are never called). Injecting a prototype into a singleton results in a single prototype instance for the life of the singleton unless you use `ObjectFactory<T>` or `@Lookup`.

**Lazy init:** `@Lazy` on a bean or globally via `spring.main.lazy-initialization=true` defers instantiation to first access. Useful for reducing startup time in development. In production, prefer eager init so startup fails fast if a dependency is missing, rather than failing mid-request.

---

## 2. Bean Lifecycle

The full lifecycle of a singleton bean:

```
1. BeanDefinition registered (scanning, @Bean, XML)
       │
       ▼
2. BeanFactoryPostProcessor runs (PropertySourcesPlaceholderConfigurer, etc.)
       │
       ▼
3. Instantiation (constructor injection preferred; field injection via reflection)
       │
       ▼
4. Property population (setter injection, @Value fields resolved)
       │
       ▼
5. BeanNameAware.setBeanName(String name)
6. BeanFactoryAware.setBeanFactory(BeanFactory)
7. ApplicationContextAware.setApplicationContext(ApplicationContext)
       │
       ▼
8. BeanPostProcessor.postProcessBeforeInitialization()   ← AOP proxy creation happens HERE
       │
       ▼
9. @PostConstruct method / InitializingBean.afterPropertiesSet()
       │
       ▼
10. BeanPostProcessor.postProcessAfterInitialization()
       │
       ▼
11. Bean ready — in singleton cache
       │
       ▼  (on context close)
12. @PreDestroy method / DisposableBean.destroy()
```

AOP proxying happens at step 8 (`postProcessAfterInitialization` in `AbstractAutoProxyCreator`). The original bean is wrapped in a proxy, and the proxy is placed into the singleton cache. Any call to `applicationContext.getBean(OrderService.class)` returns the proxy, not the original — which is exactly why self-invocation bypasses it.

---

## 3. Proxies — CGLIB vs JDK Dynamic

Spring creates proxies for beans annotated with `@Transactional`, `@Async`, `@Cacheable`, or any Spring AOP pointcut.

**JDK dynamic proxy:** Created via `java.lang.reflect.Proxy.newProxyInstance()`. Requires the bean to implement at least one interface. The proxy implements the same interface(s). Method calls are dispatched through `InvocationHandler`.

**CGLIB subclass proxy:** Generates a bytecode subclass of the bean class at runtime. Does not require interfaces. All non-`final` methods are overridden to intercept calls. `final` methods on a CGLIB proxy are not intercepted — a common pitfall.

**When each applies:**

| Condition | Proxy type |
|---|---|
| Bean has at least one interface AND `spring.aop.proxy-target-class=false` | JDK dynamic |
| `@EnableTransactionManagement(proxyTargetClass=true)` or `spring.aop.proxy-target-class=true` | CGLIB |
| Bean has no interfaces | CGLIB (always) |
| Spring Boot default | CGLIB (since Spring Boot 2.0) |

Spring Boot defaults to `proxyTargetClass=true` (CGLIB for all) since 2.0. This avoids surprises when you inject by class type rather than interface type, but it means your classes cannot be `final` and your transactional methods cannot be `final` or `private`.

---

## 4. @Transactional Deep Dive

### Propagation levels

| Propagation | Behaviour |
|---|---|
| `REQUIRED` (default) | Join existing tx; create new one if none |
| `REQUIRES_NEW` | Suspend existing tx; always create a new one; inner commit/rollback independent |
| `NESTED` | Savepoint within existing tx; inner rollback rolls back to savepoint only |
| `SUPPORTS` | Join if exists; non-tx if none |
| `NOT_SUPPORTED` | Suspend existing tx; run non-tx |
| `MANDATORY` | Must have existing tx; throw if none |
| `NEVER` | Must NOT have existing tx; throw if one exists |

**`REQUIRES_NEW` vs `NESTED`:** Use `REQUIRES_NEW` when the inner operation must commit independently (audit log that must persist even if the outer tx rolls back). Use `NESTED` when you want a savepoint — the outer tx still controls overall commit/rollback.

### Self-invocation trap

```java
// BROKEN: this.applyDiscount() bypasses the proxy
@Service
public class OrderService {

    @Transactional
    public void placeOrder(Order order) {
        save(order);
        this.applyDiscount(order);  // calls the real method, NOT the proxy
    }

    @Transactional(propagation = Propagation.REQUIRES_NEW)
    public void applyDiscount(Order order) {
        // This REQUIRES_NEW transaction is NEVER started — the proxy is bypassed
        recordDiscount(order);
    }
}
```

The proxy wraps the bean. `this.applyDiscount()` calls directly on the unwrapped bean — the transaction interceptor in the proxy is never invoked.

### Rollback rules

By default, Spring rolls back only on unchecked exceptions (`RuntimeException` and its subclasses) and `Error`. Checked exceptions do NOT trigger rollback unless explicitly listed.

```java
// rollbackFor is required to roll back on a checked exception
@Transactional(rollbackFor = InsufficientFundsException.class)
public void transfer(String from, String to, BigDecimal amount) throws InsufficientFundsException {
    // throws checked InsufficientFundsException → rolls back only because of rollbackFor
}
```

### `readOnly=true`

`@Transactional(readOnly=true)` sets Hibernate's `FlushMode` to `MANUAL` — Hibernate never checks for dirty entities and never issues UPDATE statements at flush time. On read-heavy endpoints this eliminates the flush overhead. It also signals to the JDBC driver (and some connection pools) that the connection may use a read replica.

---

## Code Snippet 1 — Self-Invocation Fix

```java
package com.example.springcore;

import org.springframework.context.ApplicationContext;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

@Service
public class OrderService {

    private final OrderRepository orderRepository;
    private final DiscountRepository discountRepository;
    private final ApplicationContext applicationContext;

    public OrderService(OrderRepository orderRepository,
                        DiscountRepository discountRepository,
                        ApplicationContext applicationContext) {
        this.orderRepository = orderRepository;
        this.discountRepository = discountRepository;
        this.applicationContext = applicationContext;
    }

    @Transactional
    public void placeOrder(Order order) {
        orderRepository.save(order);

        // FIX 1: get the Spring-managed proxy via ApplicationContext
        // This ensures the REQUIRES_NEW transaction interceptor fires
        OrderService proxy = applicationContext.getBean(OrderService.class);
        proxy.applyDiscount(order);
    }

    @Transactional(propagation = Propagation.REQUIRES_NEW)
    public void applyDiscount(Order order) {
        // Now runs in its own transaction — will commit even if outer tx rolls back
        discountRepository.save(new DiscountRecord(order.getId(), order.getDiscountCode()));
    }
}
```

**Alternative fix — split into separate bean:**

```java
package com.example.springcore;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

// Separate bean = separate proxy = no self-invocation
@Service
public class DiscountService {

    private final DiscountRepository discountRepository;

    public DiscountService(DiscountRepository discountRepository) {
        this.discountRepository = discountRepository;
    }

    @Transactional(propagation = Propagation.REQUIRES_NEW)
    public void applyDiscount(Order order) {
        discountRepository.save(new DiscountRecord(order.getId(), order.getDiscountCode()));
    }
}

@Service
public class OrderServiceV2 {

    private final OrderRepository orderRepository;
    private final DiscountService discountService;

    public OrderServiceV2(OrderRepository orderRepository, DiscountService discountService) {
        this.orderRepository = orderRepository;
        this.discountService = discountService;
    }

    @Transactional
    public void placeOrder(Order order) {
        orderRepository.save(order);
        discountService.applyDiscount(order);  // calls through DiscountService proxy — correct
    }
}
```

---

## Code Snippet 2 — BeanPostProcessor to Log Proxy Types

```java
package com.example.springcore;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.BeansException;
import org.springframework.beans.factory.config.BeanPostProcessor;
import org.springframework.stereotype.Component;

import java.lang.reflect.Proxy;

/**
 * Logs whether each Spring-managed bean is a JDK dynamic proxy, a CGLIB proxy,
 * or the raw implementation — useful for diagnosing @Transactional issues.
 */
@Component
public class ProxyTypeLogger implements BeanPostProcessor {

    private static final Logger log = LoggerFactory.getLogger(ProxyTypeLogger.class);

    @Override
    public Object postProcessAfterInitialization(Object bean, String beanName) throws BeansException {
        Class<?> clazz = bean.getClass();

        if (Proxy.isProxyClass(clazz)) {
            log.debug("Bean '{}' is a JDK dynamic proxy implementing: {}",
                    beanName, java.util.Arrays.toString(clazz.getInterfaces()));
        } else if (clazz.getName().contains("$$SpringCGLIB$$") || clazz.getName().contains("$$EnhancerBySpringCGLIB$$")) {
            log.debug("Bean '{}' is a CGLIB proxy; superclass: {}",
                    beanName, clazz.getSuperclass().getName());
        } else {
            log.trace("Bean '{}' is unwrapped: {}", beanName, clazz.getName());
        }

        return bean;  // always return the bean unchanged
    }
}
```

Run with `logging.level.com.example.springcore.ProxyTypeLogger=DEBUG` and you will see every transactional service logged as CGLIB in a default Spring Boot app.

---

## Debugging

| Symptom | Likely cause | Fix |
|---|---|---|
| `@Transactional` method runs but database changes are not committed | Self-invocation — `this.method()` bypasses proxy | Inject the bean via `ApplicationContext.getBean()` or move to a separate `@Service` |
| Checked exception thrown but transaction not rolled back | Default rollback rule only covers `RuntimeException` | Add `@Transactional(rollbackFor = YourCheckedException.class)` |
| `final` method on `@Service` not intercepted by AOP | CGLIB cannot override `final` methods | Remove `final`; Spring Boot 2+ uses CGLIB by default |
| Prototype bean injected into singleton always returns same instance | Spring injects prototype once during singleton creation | Use `ObjectFactory<PrototypeBean>` or `@Lookup` to get a fresh instance per call |
| `BeanCurrentlyInCreationException` on startup | Circular dependency — A depends on B which depends on A | Refactor to remove cycle; `@Lazy` on one injection point as a last resort |
| `@Async` method blocks the caller | Called on the same bean via `this` reference | Same self-invocation issue; `@Async` only fires through the proxy |
| Application starts with wrong `@Value` | `BeanFactoryPostProcessor` ran after `PropertySourcesPlaceholderConfigurer` | Implement `BeanFactoryPostProcessor` correctly; never call `getBean()` inside it |

---

## Checkpoint

1. **What is the difference between `BeanFactory` and `ApplicationContext`? Which does Spring Boot use?**
   > `ApplicationContext` extends `BeanFactory` with event publishing, eager singleton init, and AOP auto-proxy. Spring Boot always uses `ApplicationContext` (specifically `AnnotationConfigServletWebServerApplicationContext` or the reactive variant).

2. **At what lifecycle step does Spring create AOP proxies?**
   > `BeanPostProcessor.postProcessAfterInitialization()` — step 10 in the lifecycle. `AbstractAutoProxyCreator` subclasses handle this.

3. **When does Spring use CGLIB vs JDK dynamic proxy? What breaks with CGLIB?**
   > CGLIB when no interface or when `proxyTargetClass=true` (Spring Boot default). `final` classes and `final` methods cannot be proxied by CGLIB — transactional annotations on them are silently ignored.

4. **Explain self-invocation. Write the failing code pattern and name two correct fixes.**
   > `this.annotatedMethod()` calls the real object, bypassing the proxy. Fix 1: inject `ApplicationContext` and call `ctx.getBean(ThisClass.class).annotatedMethod()`. Fix 2: move the annotated method to a separate `@Service` bean.

5. **A `@Transactional` method throws `IOException`. Does the transaction roll back by default?**
   > No. `IOException` is a checked exception. Spring only rolls back on `RuntimeException` and `Error` by default. Add `@Transactional(rollbackFor = IOException.class)` to change this.

6. **What does `@Transactional(readOnly=true)` do at the Hibernate level?**
   > Sets `FlushMode` to `MANUAL`, disabling dirty-checking and preventing Hibernate from issuing UPDATE/INSERT at flush time. Improves performance on read-only endpoints and can signal the driver to use a read replica.

7. **What is `REQUIRES_NEW` propagation and when would you use it over `REQUIRED`?**
   > `REQUIRES_NEW` suspends the current transaction and starts a fresh one; inner commit/rollback is completely independent. Use for audit logs or idempotency records that must persist even if the outer transaction rolls back.

➡ Next: **MVC vs WebFlux** — when thread-per-request runs out of threads and what the reactive event loop model costs you in debuggability.
