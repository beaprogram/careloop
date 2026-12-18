import { LightningElement } from "lwc";
import searchItems from "@salesforce/apex/ItemSearchController.searchItems";
import getCategories from "@salesforce/apex/ItemSearchController.getCategories";
import reserveItem from "@salesforce/apex/ItemSearchController.reserveItem";
import { reduceErrors } from "c/errorUtils";

export const SEARCH_DELAY_MS = 300;
const ALL = "";

/**
 * Staff search for available equipment and reserve it for a borrower.
 * Keyboard: native buttons in every row, Escape closes the reserve panel, focus moves into the
 * panel when it opens and back to the row button when it closes. Results are announced in a
 * polite live region.
 */
export default class ItemSearch extends LightningElement {
  searchTerm = "";
  category = ALL;
  categoryOptions = [{ label: "All categories", value: ALL }];
  items = [];
  isLoading = false;
  hasSearched = false;
  errorMessage;
  successMessage;
  announcement = "";
  selectedItem;
  borrowerId;
  dueDate;
  isSaving = false;

  searchTimeout;
  lastSelectedId;

  connectedCallback() {
    this.loadCategories();
    this.runSearch();
  }

  disconnectedCallback() {
    clearTimeout(this.searchTimeout);
  }

  async loadCategories() {
    try {
      const values = await getCategories();
      this.categoryOptions = [
        { label: "All categories", value: ALL },
        ...values.map((v) => ({ label: v, value: v }))
      ];
    } catch (error) {
      this.errorMessage = reduceErrors(error).join(" ");
    }
  }

  get hasItems() {
    return this.items.length > 0;
  }

  get showEmpty() {
    return this.hasSearched && !this.isLoading && this.items.length === 0;
  }

  get confirmDisabled() {
    return !this.borrowerId || this.isSaving;
  }

  handleTermChange(event) {
    this.searchTerm = event.detail.value;
    this.scheduleSearch();
  }

  handleCategoryChange(event) {
    this.category = event.detail.value;
    this.runSearch();
  }

  scheduleSearch() {
    clearTimeout(this.searchTimeout);
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this.searchTimeout = setTimeout(() => this.runSearch(), SEARCH_DELAY_MS);
  }

  async runSearch() {
    this.isLoading = true;
    this.errorMessage = undefined;
    try {
      const rows = await searchItems({
        term: this.searchTerm,
        category: this.category || null
      });
      this.items = rows.map((row) => ({
        ...row,
        reserveLabel: `Reserve ${row.assetTag}, ${row.modelName}`
      }));
      this.announcement = `${this.items.length} available ${this.items.length === 1 ? "item" : "items"} found.`;
    } catch (error) {
      this.items = [];
      this.errorMessage = reduceErrors(error).join(" ");
      this.announcement = this.errorMessage;
    } finally {
      this.isLoading = false;
      this.hasSearched = true;
    }
  }

  handleSelect(event) {
    const id = event.currentTarget.dataset.itemId;
    this.selectedItem = this.items.find((item) => item.id === id);
    this.lastSelectedId = id;
    this.borrowerId = undefined;
    this.dueDate = undefined;
    this.successMessage = undefined;
    // Move focus into the panel after it renders.
    Promise.resolve().then(() => {
      const heading = this.template.querySelector('[data-id="panel-heading"]');
      if (heading) {
        heading.focus();
      }
    });
  }

  handlePanelKeydown(event) {
    if (event.key === "Escape") {
      event.stopPropagation();
      this.closePanel();
    }
  }

  closePanel() {
    const returnTo = this.lastSelectedId;
    this.selectedItem = undefined;
    Promise.resolve().then(() => {
      const button = this.template.querySelector(
        `button[data-item-id="${returnTo}"]`
      );
      if (button) {
        button.focus();
      }
    });
  }

  handleBorrowerChange(event) {
    this.borrowerId = event.detail.recordId;
  }

  handleDueDateChange(event) {
    this.dueDate = event.detail.value;
  }

  async handleConfirm() {
    if (!this.selectedItem || !this.borrowerId) {
      return;
    }
    this.isSaving = true;
    this.errorMessage = undefined;
    const tag = this.selectedItem.assetTag;
    try {
      await reserveItem({
        itemId: this.selectedItem.id,
        borrowerId: this.borrowerId,
        dueDate: this.dueDate || null
      });
      this.successMessage = `${tag} is reserved.`;
      this.announcement = this.successMessage;
      this.selectedItem = undefined;
      await this.runSearch();
      this.announcement = this.successMessage;
    } catch (error) {
      this.errorMessage = reduceErrors(error).join(" ");
      this.announcement = this.errorMessage;
    } finally {
      this.isSaving = false;
    }
  }
}
