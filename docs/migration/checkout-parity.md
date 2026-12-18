# Checkout migration: Visualforce to LWC parity checklist

The legacy page is `pages/LoanCheckout.page` (controller `LoanCheckoutController`). The replacement is the `loanCheckout` Lightning web component (controller `CheckoutLwcController`). Both call `CheckoutService`, so business rules are shared.

## How the switch works

The **Checkout** tab shows the `checkoutRouter` component. Users with the `CareLoop_LWC_Checkout` custom permission (from the **CareLoop LWC Checkout Pilot** permission set) get the new component. Everyone else gets the Visualforce page inside the same tab, with a link to open it in a new tab.

- **Roll out:** assign CareLoop LWC Checkout Pilot to more users.
- **Roll back:** remove the permission set assignment. No deployment is needed. The next page load shows Visualforce again.
- **Rollback test:** `CheckoutLwcControllerTest.rollbackByRemovingThePilotPermissionSet` assigns the permission set, checks the new checkout is used, deletes the assignment, checks the switch is off and then completes a checkout through the Visualforce controller as the same user. The Jest test `checkoutRouter` "rollback" checks the component shows the Visualforce page when the switch is off.

## Parity

| #   | Behaviour                                                                      | Visualforce test                                              | LWC status | LWC test                                                                                                                  |
| --- | ------------------------------------------------------------------------------ | ------------------------------------------------------------- | ---------- | ------------------------------------------------------------------------------------------------------------------------- |
| 1   | Lists Reserved loans with loan number, asset tag, model, borrower and due date | `LoanCheckoutControllerTest.checkOutReturnAndCancelFromPage`  | Done       | Jest `loanCheckout` "parity 1 and 2"; Apex `CheckoutLwcControllerTest.listsLoansAndRunsEachActionWithTheLightningChannel` |
| 2   | Lists On Loan loans with an Overdue marker                                     | `LoanCheckoutControllerTest.checkOutReturnAndCancelFromPage`  | Done       | Jest `loanCheckout` "parity 1 and 2"                                                                                      |
| 3   | Search by asset tag or borrower name                                           | `LoanCheckoutControllerTest.searchFiltersByAssetTag`          | Done       | Jest `loanCheckout` "parity 3" (search as you type, 300 ms pause)                                                         |
| 4   | Check out a reserved loan (loan On Loan, item On Loan, channel recorded)       | `CheckoutServiceTest.checkOutThenReturn`                      | Done       | Jest `loanCheckout` "parity 4 and 7"; Apex `CheckoutLwcControllerTest.listsLoansAndRunsEachActionWithTheLightningChannel` |
| 5   | Cancel a reservation (item becomes Available)                                  | `CheckoutServiceTest.cancelFreesTheItem`                      | Done       | Jest `loanCheckout` "parity 5"; Apex as row 4                                                                             |
| 6   | Return a loan (item goes to Inspection)                                        | `CheckoutServiceTest.checkOutThenReturn`                      | Done       | Jest `loanCheckout` "parity 6"; Apex as row 4                                                                             |
| 7   | Shows a success message after each action                                      | `LoanCheckoutControllerTest.checkOutReturnAndCancelFromPage`  | Done       | Jest `loanCheckout` "parity 4 and 7" (also announced in a live region)                                                    |
| 8   | Stale row (already changed by someone else) shows an error, not a crash        | `LoanCheckoutControllerTest.errorShownForStaleRow`            | Done       | Jest `loanCheckout` "parity 8"; Apex as row 4 (second checkout returns WRONG_STATUS)                                      |
| 9   | User without CareLoop Staff sees a clear message                               | `LoanCheckoutControllerTest.userWithoutPermissionSeesMessage` | Done       | Jest `loanCheckout` "parity 9"; Apex `CheckoutLwcControllerTest.userWithoutStaffAccessGetsAClearMessage`                  |
| 10  | Borrower names and other text are HTML escaped                                 | Visualforce escapes merge fields by default                   | Done       | Jest `loanCheckout` "parity 10" (LWC templates render text, never HTML)                                                   |
| 11  | Records the checkout channel                                                   | `LoanCheckoutControllerTest.checkOutReturnAndCancelFromPage`  | Done       | Apex as row 4: the LWC records `Lightning Console`, Visualforce records `Visualforce`                                     |
| 12  | Link to the printable loan agreement (PDF)                                     | Page markup (added in checkpoint 9)                           | Done       | Jest `loanCheckout` "parity 12"; `LoanAgreementControllerTest`                                                            |

Improvements in the LWC that the Visualforce page does not have: search as you type, per-row busy state so an action cannot be clicked twice, a live region for screen readers, accessible button labels that name the loan, asset tag and borrower, and an automated axe-core check.

Known limits of the Visualforce page, accepted because it is the fallback: full page area re-renders on every action, no keyboard shortcuts, at most 50 rows per list. The LWC keeps the same 50-row limit per list.
