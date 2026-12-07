---
name: refactor
description: Refactor code surgically to gradually improve maintainability without changing behavior. Covers extracting and breaking down god functions, improving type safety, eliminating code smells, and applying design patterns. Don't use for changing external behavior.
metadata:
  creator: Stefan Grandl
  author: Stefan Grandl  
  version: 1.0.0
  repository: https://github.com/dirnbauer/webconsulting-skills/blob/main/skills/refactor/SKILL.md
  license: MIT
---

# Refactor

## Overview

Improve code structure and readability without changing external behavior. Refactoring is gradual evolution, not revolution. Use this for improving existing code, not rewriting from scratch.

## When to Use

Use this skill when:

- Code is hard to understand or maintain
- Functions/classes are too large
- Code smells need addressing
- Adding features is difficult due to code structure
- User asks "clean up this code", "refactor this", "improve this"

## Refactoring Principles

### The Golden Rules

1. **Behavior is preserved** - Refactoring doesn't change what the code does, only how.
2. **Small steps** - Make tiny changes, test after each.
3. **Version control is your friend** - Commit before and after each safe state.
4. **Tests are essential** - Without tests, you're not refactoring, you're editing.
5. **One thing at a time** - Don't mix refactoring with feature changes.

### When NOT to use

- If external behavior shall be modified.
- Critical production code without tests (add tests first)
- "Just because" - need a clear purpose


## Common Code Smells & Fixes

### 1. Long Method/Function

```diff
# BAD: 200-line function that does everything
- async def process_order(order_id):
-     # 50 lines: fetch order
-     # 30 lines: validate order
-     # 40 lines: calculate pricing
-     # 30 lines: update inventory
-     # 20 lines: create shipment
-     # 30 lines: send notifications
-     pass

# GOOD: Broken into focused functions
+ async def process_order(order_id):
+     order = await fetch_order(order_id)
+     validate_order(order)
+     pricing = calculate_pricing(order)
+     await update_inventory(order)
+     shipment = await create_shipment(order)
+     await send_notifications(order, pricing, shipment)
+     return {
+         "order": order,
+         "pricing": pricing,
+         "shipment": shipment,
+     }
```

### 2. Duplicated Code

```diff
# BAD: Same logic in multiple places
- def calculate_user_discount(user):
-     if user.membership == "gold":
-         return user.total * 0.2
-     if user.membership == "silver":
-         return user.total * 0.1
-     return 0
-
- def calculate_order_discount(order):
-     if order.user.membership == "gold":
-         return order.total * 0.2
-     if order.user.membership == "silver":
-         return order.total * 0.1
-     return 0

# GOOD: Extract common logic
+ def get_membership_discount_rate(membership):
+     rates = {"gold": 0.2, "silver": 0.1}
+     return rates.get(membership, 0)
+
+ def calculate_user_discount(user):
+     return user.total * get_membership_discount_rate(user.membership)
+
+ def calculate_order_discount(order):
+     return order.total * get_membership_discount_rate(order.user.membership)
```

### 3. Large Class/Module

```diff
# BAD: God object that knows too much
- class UserManager:
-     def create_user(self):
-         pass
-
-     def update_user(self):
-         pass
-
-     def delete_user(self):
-         pass
-
-     def send_email(self):
-         pass
-
-     def generate_report(self):
-         pass
-
-     def handle_payment(self):
-         pass
-
-     def validate_address(self):
-         pass
-
-     # 50 more methods...

# GOOD: Single responsibility per class
+ class UserService:
+     def create(self, data):
+         pass
+
+     def update(self, user_id, data):
+         pass
+
+     def delete(self, user_id):
+         pass
+
+ class EmailService:
+     def send(self, to, subject, body):
+         pass
+
+ class ReportService:
+     def generate(self, report_type, params):
+         pass
+
+ class PaymentService:
+     def process(self, amount, method):
+         pass
```

### 4. Long Parameter List

```diff
# BAD: Too many parameters
- def create_user(email, password, name, age, address, city, country, phone):
-     pass

# GOOD: Group related parameters
+ from dataclasses import dataclass
+
+ @dataclass
+ class Address:
+     street: str | None = None
+     city: str | None = None
+     country: str | None = None
+
+ @dataclass
+ class UserData:
+     email: str
+     password: str
+     name: str
+     age: int | None = None
+     address: Address | None = None
+     phone: str | None = None
+
+ def create_user(data: UserData):
+     pass

# EVEN BETTER: Use builder pattern for complex construction
+ user = (
+     UserBuilder()
+     .email("test@example.com")
+     .password("secure123")
+     .name("Test User")
+     .address(address)
+     .build()
+ )
```

### 5. Feature Envy

```diff
# BAD: Method that uses another object's data more than its own
- class Order:
-     def calculate_discount(self, user):
-         if user.membership_level == "gold":
-             return self.total * 0.2
-         if user.account_age > 365:
-             return self.total * 0.1
-         return 0

# GOOD: Move logic to the object that owns the data
+ class User:
+     def get_discount_rate(self, order_total):
+         if self.membership_level == "gold":
+             return 0.2
+         if self.account_age > 365:
+             return 0.1
+         return 0
+
+ class Order:
+     def calculate_discount(self, user):
+         return self.total * user.get_discount_rate(self.total)
```

### 6. Primitive Obsession

```diff
# BAD: Using primitives for domain concepts
- def send_email(to, subject, body):
-     pass
-
- send_email("user@example.com", "Hello", "...")
-
- def create_phone(country, number):
-     return f"{country}-{number}"

# GOOD: Use domain types
+ import re
+ from dataclasses import dataclass
+
+ @dataclass(frozen=True)
+ class Email:
+     value: str
+
+     def __post_init__(self):
+         if not self.is_valid(self.value):
+             raise ValueError("Invalid email")
+
+     @staticmethod
+     def create(value: str) -> "Email":
+         return Email(value)
+
+     @staticmethod
+     def is_valid(email: str) -> bool:
+         return bool(re.match(r"^[^\s@]+@[^\s@]+\.[^\s@]+$", email))
+
+ @dataclass(frozen=True)
+ class PhoneNumber:
+     country: str
+     number: str
+
+     def __post_init__(self):
+         if not self.is_valid(self.country, self.number):
+             raise ValueError("Invalid phone")
+
+     def __str__(self) -> str:
+         return f"{self.country}-{self.number}"
+
+     @staticmethod
+     def is_valid(country: str, number: str) -> bool:
+         return bool(country and number)
+
+ # Usage
+ email = Email.create("user@example.com")
+ phone = PhoneNumber("1", "555-1234")
```

### 7. Magic Numbers/Strings

```diff
# BAD: Unexplained values
- if user.status == 2:
-     pass
- discount = total * 0.15
- schedule_callback(callback, 86400)

# GOOD: Named constants
+ from enum import IntEnum
+
+ class UserStatus(IntEnum):
+     ACTIVE = 1
+     INACTIVE = 2
+     SUSPENDED = 3
+
+ DISCOUNT_RATES = {
+     "STANDARD": 0.1,
+     "PREMIUM": 0.15,
+     "VIP": 0.2,
+ }
+
+ ONE_DAY_SECONDS = 24 * 60 * 60
+
+ if user.status == UserStatus.INACTIVE:
+     pass
+ discount = total * DISCOUNT_RATES["PREMIUM"]
+ schedule_callback(callback, ONE_DAY_SECONDS)
```

### 8. Nested Conditionals

```diff
# BAD: Arrow code
- def process(order):
-     if order:
-         if order.user:
-             if order.user.is_active:
-                 if order.total > 0:
-                     return process_order(order)
-                 else:
-                     return {"error": "Invalid total"}
-             else:
-                 return {"error": "User inactive"}
-         else:
-             return {"error": "No user"}
-     else:
-         return {"error": "No order"}

# GOOD: Guard clauses / early returns
+ def process(order):
+     if not order:
+         return {"error": "No order"}
+     if not order.user:
+         return {"error": "No user"}
+     if not order.user.is_active:
+         return {"error": "User inactive"}
+     if order.total <= 0:
+         return {"error": "Invalid total"}
+     return process_order(order)

# EVEN BETTER: Using Result type
+ def process(order) -> Result[ProcessedOrder, Error]:
+     return (
+         Result.combine(
+             [
+                 validate_order_exists(order),
+                 validate_user_exists(order),
+                 validate_user_active(order.user),
+                 validate_order_total(order),
+             ]
+         )
+         .flat_map(lambda _: process_order(order))
+     )
```

### 9. Dead Code

```diff
# BAD: Unused code lingers
- def old_implementation():
-     pass
- DEPRECATED_VALUE = 5
- from somewhere import unused_thing
- # Commented out code
- # def old_code():
- #     pass

# GOOD: Remove it
+ # Delete unused functions, imports, and commented code
+ # If you need it again, git history has it
```

### 10. Inappropriate Intimacy

```diff
# BAD: One class reaches deep into another
- class OrderProcessor:
-     def process(self, order):
-         order.user.profile.address.street  # Too intimate
-         order.repository.connection.config  # Breaking encapsulation

# GOOD: Ask, don't tell
+ class OrderProcessor:
+     def process(self, order):
+         order.get_shipping_address()  # Order knows how to get it
+         order.save()  # Order knows how to save itself
```

---

## Extract Method Refactoring

### Before and After

```diff
# Before: One long function
- def print_report(users):
-     print("USER REPORT")
-     print("============")
-     print("")
-     print(f"Total users: {len(users)}")
-     print("")
-     print("ACTIVE USERS")
-     print("------------")
-     active = [user for user in users if user.is_active]
-     for user in active:
-         print(f"- {user.name} ({user.email})")
-     print("")
-     print(f"Active: {len(active)}")
-     print("")
-     print("INACTIVE USERS")
-     print("--------------")
-     inactive = [user for user in users if not user.is_active]
-     for user in inactive:
-         print(f"- {user.name} ({user.email})")
-     print("")
-     print(f"Inactive: {len(inactive)}")

# After: Extracted methods
+ def print_report(users):
+     print_header("USER REPORT")
+     print(f"Total users: {len(users)}\n")
+     print_user_section("ACTIVE USERS", [user for user in users if user.is_active])
+     print_user_section("INACTIVE USERS", [user for user in users if not user.is_active])
+
+ def print_header(title):
+     line = "=" * len(title)
+     print(title)
+     print(line)
+     print("")
+
+ def print_user_section(title, users):
+     print(title)
+     print("-" * len(title))
+     for user in users:
+         print(f"- {user.name} ({user.email})")
+     print("")
+     print(f"{title.split(' ')[0]}: {len(users)}")
+     print("")
```

---

## Introducing Type Safety

### From Untyped to Typed

```diff
# Before: No types
- def calculate_discount(user, total, membership, date):
-     if membership == "gold" and date.weekday() == 4:
-         return total * 0.25
-     if membership == "gold":
-         return total * 0.2
-     return total * 0.1

# After: Full type safety
+ from dataclasses import dataclass
+ from datetime import datetime
+ from typing import Literal
+
+ Membership = Literal["bronze", "silver", "gold"]
+
+ @dataclass(frozen=True)
+ class User:
+     user_id: str
+     name: str
+     membership: Membership
+
+ @dataclass(frozen=True)
+ class DiscountResult:
+     original: float
+     discount: float
+     final: float
+     rate: float
+
+ def calculate_discount(
+     user: User,
+     total: float,
+     date: datetime | None = None,
+ ) -> DiscountResult:
+     if total < 0:
+         raise ValueError("Total cannot be negative")
+
+     if date is None:
+         date = datetime.now()
+
+     rate = 0.1  # Default bronze
+
+     if user.membership == "gold" and date.weekday() == 4:
+         rate = 0.25  # Friday bonus for gold
+     elif user.membership == "gold":
+         rate = 0.2
+     elif user.membership == "silver":
+         rate = 0.15
+
+     discount = total * rate
+
+     return DiscountResult(
+         original=total,
+         discount=discount,
+         final=total - discount,
+         rate=rate,
+     )
```

---

## Design Patterns for Refactoring

### Strategy Pattern

```diff
# Before: Conditional logic
- def calculate_shipping(order, method):
-     if method == "standard":
-         return 0 if order.total > 50 else 5.99
-     elif method == "express":
-         return 9.99 if order.total > 100 else 14.99
-     elif method == "overnight":
-         return 29.99

# After: Strategy pattern
+ from abc import ABC, abstractmethod
+
+ class ShippingStrategy(ABC):
+     @abstractmethod
+     def calculate(self, order) -> float:
+         raise NotImplementedError
+
+ class StandardShipping(ShippingStrategy):
+     def calculate(self, order) -> float:
+         return 0 if order.total > 50 else 5.99
+
+ class ExpressShipping(ShippingStrategy):
+     def calculate(self, order) -> float:
+         return 9.99 if order.total > 100 else 14.99
+
+ class OvernightShipping(ShippingStrategy):
+     def calculate(self, order) -> float:
+         return 29.99
+
+ def calculate_shipping(order, strategy: ShippingStrategy) -> float:
+     return strategy.calculate(order)
```

### Chain of Responsibility

```diff
# Before: Nested validation
- def validate(user):
-     errors = []
-     if not user.email:
-         errors.append("Email required")
-     elif not is_valid_email(user.email):
-         errors.append("Invalid email")
-     if not user.name:
-         errors.append("Name required")
-     if user.age < 18:
-         errors.append("Must be 18+")
-     if user.country == "blocked":
-         errors.append("Country not supported")
-     return errors

# After: Chain of responsibility
+ from abc import ABC, abstractmethod
+
+ class Validator(ABC):
+     def __init__(self):
+         self._next = None
+
+     def set_next(self, validator: "Validator") -> "Validator":
+         self._next = validator
+         return validator
+
+     def validate(self, user) -> str | None:
+         error = self.do_validate(user)
+         if error:
+             return error
+         if self._next:
+             return self._next.validate(user)
+         return None
+
+     @abstractmethod
+     def do_validate(self, user) -> str | None:
+         raise NotImplementedError
+
+ class EmailRequiredValidator(Validator):
+     def do_validate(self, user) -> str | None:
+         return "Email required" if not user.email else None
+
+ class EmailFormatValidator(Validator):
+     def do_validate(self, user) -> str | None:
+         return "Invalid email" if user.email and not is_valid_email(user.email) else None
+
+ # Build the chain
+ validator = EmailRequiredValidator()
+ validator.set_next(EmailFormatValidator()) \
+     .set_next(NameRequiredValidator()) \
+     .set_next(AgeValidator()) \
+     .set_next(CountryValidator())
```

---

## Refactoring Steps

### Safe Refactoring Process

1. PREPARE
   - Ensure tests exist (write them if missing)
   - Commit current state
   - Create feature branch

2. IDENTIFY
   - Find the code smell to address
   - Understand what the code does
   - Plan the refactoring

3. REFACTOR (small steps)
   - Make one small change
   - Run tests
   - Commit if tests pass
   - Repeat

4. VERIFY
   - All tests pass
   - Manual testing if needed
   - Performance unchanged or improved

5. CLEAN UP
   - Update comments
   - Update documentation
   - Final commit

## Refactoring Checklist

### Code Quality

- [ ] Functions are small (< 50 lines)
- [ ] Functions do one thing
- [ ] No duplicated code
- [ ] Descriptive names (variables, functions, classes)
- [ ] No magic numbers/strings
- [ ] Dead code removed

### Structure

- [ ] Related code is together
- [ ] Clear module boundaries
- [ ] Dependencies flow in one direction
- [ ] No circular dependencies

### Type Safety

- [ ] Types defined for all public APIs
- [ ] No `any` types without justification
- [ ] Nullable types explicitly marked

### Testing

- [ ] Refactored code is tested
- [ ] Tests cover edge cases
- [ ] All tests pass

## Common Refactoring Operations

| Operation                                     | Description                           |
| --------------------------------------------- | ------------------------------------- |
| Extract Method                                | Turn code fragment into method        |
| Extract Class                                 | Move behavior to new class            |
| Extract Interface                             | Create interface from implementation  |
| Inline Method                                 | Move method body back to caller       |
| Inline Class                                  | Move class behavior to caller         |
| Pull Up Method                                | Move method to superclass             |
| Push Down Method                              | Move method to subclass               |
| Rename Method/Variable                        | Improve clarity                       |
| Introduce Parameter Object                    | Group related parameters              |
| Replace Conditional with Polymorphism         | Use polymorphism instead of switch/if |
| Replace Magic Number with Constant            | Named constants                       |
| Decompose Conditional                         | Break complex conditions              |
| Consolidate Conditional                       | Combine duplicate conditions          |
| Replace Nested Conditional with Guard Clauses | Early returns                         |
| Introduce Null Object                         | Eliminate null checks                 |
| Replace Type Code with Class/Enum             | Strong typing                         |
| Replace Inheritance with Delegation           | Composition over inheritance          |
