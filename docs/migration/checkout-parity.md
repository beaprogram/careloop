# Checkout migration: Visualforce to LWC parity checklist

The legacy page is `pages/LoanCheckout.page` (controller `LoanCheckoutController`). The replacement is the `loanCheckout` Lightning web component (checkpoint 9). Both call `CheckoutService`, so business rules are shared. This checklist lists what the Visualforce page does today. The LWC column is filled in when the component is built, and each row names the test that proves it.

| #   | Behaviour of the Visualforce page                                              | Visualforce test                                              | LWC status | LWC test |
| --- | ------------------------------------------------------------------------------ | ------------------------------------------------------------- | ---------- | -------- |
| 1   | Lists Reserved loans with loan number, asset tag, model, borrower and due date | `LoanCheckoutControllerTest.checkOutReturnAndCancelFromPage`  | Planned    |          |
| 2   | Lists On Loan loans with an Overdue marker                                     | `LoanCheckoutControllerTest.checkOutReturnAndCancelFromPage`  | Planned    |          |
| 3   | Search by asset tag or borrower name                                           | `LoanCheckoutControllerTest.searchFiltersByAssetTag`          | Planned    |          |
| 4   | Check out a reserved loan (loan On Loan, item On Loan, channel recorded)       | `CheckoutServiceTest.checkOutThenReturn`                      | Planned    |          |
| 5   | Cancel a reservation (item becomes Available)                                  | `CheckoutServiceTest.cancelFreesTheItem`                      | Planned    |          |
| 6   | Return a loan (item goes to Inspection)                                        | `CheckoutServiceTest.checkOutThenReturn`                      | Planned    |          |
| 7   | Shows a success message after each action                                      | `LoanCheckoutControllerTest.checkOutReturnAndCancelFromPage`  | Planned    |          |
| 8   | Stale row (already changed by someone else) shows an error, not a crash        | `LoanCheckoutControllerTest.errorShownForStaleRow`            | Planned    |          |
| 9   | User without CareLoop Staff sees a clear message                               | `LoanCheckoutControllerTest.userWithoutPermissionSeesMessage` | Planned    |          |
| 10  | Borrower names and other text are HTML escaped                                 | Visualforce escapes merge fields by default                   | Planned    |          |
| 11  | Records the checkout channel as Visualforce                                    | `LoanCheckoutControllerTest.checkOutReturnAndCancelFromPage`  | Planned    |          |

Known limits of the Visualforce page, accepted for now: full page area re-renders on every action, no keyboard shortcuts, at most 50 rows per list.
