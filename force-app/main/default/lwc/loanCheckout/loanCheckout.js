import { LightningElement } from "lwc";
import getLoans from "@salesforce/apex/CheckoutLwcController.getLoans";
import checkOut from "@salesforce/apex/CheckoutLwcController.checkOut";
import returnLoan from "@salesforce/apex/CheckoutLwcController.returnLoan";
import cancelReservation from "@salesforce/apex/CheckoutLwcController.cancelReservation";
import { reduceErrors } from "c/errorUtils";

export const SEARCH_DELAY_MS = 300;

const ACTIONS = {
  checkout: { call: checkOut, verb: "Check out" },
  cancel: { call: cancelReservation, verb: "Cancel reservation for" },
  return: { call: returnLoan, verb: "Return" }
};

/**
 * New checkout screen (replaces the LoanCheckout Visualforce page). Same rules: everything goes
 * through CheckoutService. Adds search as you type, per-row busy state, a live region and
 * keyboard-reachable native buttons. See docs/migration/checkout-parity.md.
 */
export default class LoanCheckout extends LightningElement {
  searchTerm = "";
  reserved = [];
  active = [];
  isLoading = false;
  hasLoaded = false;
  errorMessage;
  successMessage;
  announcement = "";
  busyLoanId;
  searchTimeout;

  connectedCallback() {
    this.load();
  }

  disconnectedCallback() {
    clearTimeout(this.searchTimeout);
  }

  get hasReserved() {
    return this.reserved.length > 0;
  }

  get hasActive() {
    return this.active.length > 0;
  }

  get showReservedEmpty() {
    return this.hasLoaded && !this.hasReserved;
  }

  get showActiveEmpty() {
    return this.hasLoaded && !this.hasActive;
  }

  handleTermChange(event) {
    this.searchTerm = event.detail.value;
    clearTimeout(this.searchTimeout);
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this.searchTimeout = setTimeout(() => this.load(), SEARCH_DELAY_MS);
  }

  decorate(rows) {
    return rows.map((row) => ({
      ...row,
      checkoutLabel: `Check out ${row.name}, ${row.assetTag}, for ${row.borrowerName}`,
      cancelLabel: `Cancel reservation ${row.name}, ${row.assetTag}`,
      returnLabel: `Return ${row.name}, ${row.assetTag}, from ${row.borrowerName}`,
      agreementLabel: `Loan agreement PDF for ${row.name} (opens in a new tab)`,
      isBusy: row.id === this.busyLoanId
    }));
  }

  async load() {
    this.isLoading = true;
    try {
      const result = await getLoans({ term: this.searchTerm });
      this.reserved = this.decorate(result.reserved);
      this.active = this.decorate(result.active);
      if (!this.successMessage) {
        this.announcement = `${this.reserved.length} reserved and ${this.active.length} on loan.`;
      }
    } catch (error) {
      this.reserved = [];
      this.active = [];
      this.errorMessage = reduceErrors(error).join(" ");
      this.announcement = this.errorMessage;
    } finally {
      this.isLoading = false;
      this.hasLoaded = true;
    }
  }

  async handleAction(event) {
    const { loanId, action } = event.currentTarget.dataset;
    const spec = ACTIONS[action];
    if (!spec || this.busyLoanId) {
      return;
    }
    this.busyLoanId = loanId;
    this.errorMessage = undefined;
    this.successMessage = undefined;
    this.reserved = this.decorate(this.reserved);
    this.active = this.decorate(this.active);
    try {
      const result = await spec.call({ loanId });
      if (result.success) {
        this.successMessage = result.message;
      } else {
        this.errorMessage = result.message;
      }
    } catch (error) {
      this.errorMessage = reduceErrors(error).join(" ");
    } finally {
      this.busyLoanId = undefined;
    }
    await this.load();
    this.announcement = this.successMessage || this.errorMessage;
  }
}
