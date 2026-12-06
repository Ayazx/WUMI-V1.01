# Verified market medications

The exact-product search uses the verified legal organization of the encounter's facility. Pakistan uses an approved DRAP release. A U.S. release must be approved under the FDA source contract. Any additional country needs an approved national regulator and a verified organization country assignment. Generic Wumi formulary options are available separately. A verified registration is independent of actual stock, substitution, recalls, and dispensing regulations.

## Fixture and operator setup

Migration `20261206000243_prescribing_market_catalog.sql` creates the source contract. It contains no live products. The rollback-only pgTAP fixture supplies two synthetic Pakistani variants and a synthetic U.S. product to prove separation, similar-name selection and the issued snapshot.

Only an authorized catalog operator should load a real release through the private database administration process after pharmacy governance approval. The application exposes no client or public upload path. Use these release criteria.

1. Verify and link the facility's legal organization, including its country code.
2. Confirm rights, authoritative regulator, source URL, version, acquisition date, expiry policy, and accountable reviewer. Load from a reviewed authoritative extract. A URL alone is insufficient to verify the source.
3. Record the release in `authz.medication_catalog_releases`. Attach reviewed product registrations to that release in `authz.medication_catalog_products`. Supply generic name, optional brand, manufacturer, strength or concentration, dosage form, authorized route, and applicable release characteristic. Products with several materially distinct registered presentations or routes need distinct source entries under this release model.
4. Map each product to the correct approved Wumi formulary code and reviewed ingredient set. Never infer a formulation from a name or join a product to an arbitrary look-alike canonical code. Products without an ingredient mapping cannot be issued by the exact-product path.
5. At rotation, withdraw the previous release and install its replacement atomically. Withdraw obsolete product entries. Verify the picker, known variants, registered route, and rejected stale selections before promoting a source. Maintain approvals and evidence outside the client. Never extend an expiry solely to restore access.
6. If no current verified catalog is usable, the exact-product picker says so. Follow the local generic or pharmacist verification procedure. Do not market any fallback list as regulator-verified.

## Application behavior

- `api_search_market_medications` grants only the treatment- and facility-authorized prescriber access to search within the open encounter. It returns source metadata and exact product identity. Clinicians explicitly select the registered formulation. No dose or frequency is inferred from registration.
- `api_create_catalog_medication_request` revalidates the source, route and selection signature under locks, checks known contraindications and visible allergy status, then reuses the established prescription write. It pins the exact source and product and records the explicit dispense unit. The signed product identity and dosage snapshot cannot be replaced in place. Replaying an identical request key returns the existing prescription. Reusing a key for a different request is refused.
- Both the workstation and Flutter use the catalog RPCs. The existing generic prescribing and dispensing paths are retained. Known safety remains limited to verified inputs and authorized visible records. Dispensing uses the existing held-claim, review, safety and fresh-verification checks.
- The workstation can place a claimed prescription on operational hold and return it to review with an audited reason. Resumption leaves active clinical safety holds in force and does not hand over a product.

## Current boundaries

An approved DRAP/FDA source and pharmacist-validated product mapping remain external dependencies. This work does not certify a product or regulator feed. A live stock/lot/expiry integration, documented alternative approval and authorized substitution lifecycle, and medication returns/recall workflows are still open. The exact-product registration record does not prove which physical pack was supplied.
