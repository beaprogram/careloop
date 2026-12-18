import { LightningElement } from "lwc";
import getPendingMatches from "@salesforce/apex/RecallReviewController.getPendingMatches";
import confirmMatch from "@salesforce/apex/RecallReviewController.confirmMatch";
import rejectMatch from "@salesforce/apex/RecallReviewController.rejectMatch";
import checkSerialNumbers from "@salesforce/apex/RecallReviewController.checkSerialNumbers";
import { reduceErrors } from "c/errorUtils";

/**
 * Safety reviewers work through possible recall matches. Nothing changes until a person decides:
 * Confirm needs notes and a tick saying the official notice was checked; Reject needs notes.
 * Keyboard: native buttons, Escape closes the review panel, focus moves into the panel and back
 * to the row button. Outcomes are announced in a polite live region.
 */
export default class RecallReview extends LightningElement {
  matches = [];
  isLoading = false;
  hasLoaded = false;
  errorMessage;
  successMessage;
  announcement = "";
  selected;
  notes = "";
  checkedNotice = false;
  isSaving = false;
  lastSelectedId;
  serialText = "";
  serialHits;
  isCheckingSerials = false;

  connectedCallback() {
    this.load();
  }

  get hasMatches() {
    return this.matches.length > 0;
  }

  get showEmpty() {
    return this.hasLoaded && !this.isLoading && this.matches.length === 0;
  }

  get notesMissing() {
    return !this.notes || this.notes.trim().length === 0;
  }

  get confirmDisabled() {
    return (
      this.isSaving ||
      this.notesMissing ||
      !this.checkedNotice ||
      !this.selected?.officialUrl
    );
  }

  get rejectDisabled() {
    return this.isSaving || this.notesMissing;
  }

  get reasonLines() {
    return (this.selected?.reason || "")
      .split("\n")
      .filter((line) => line.trim().length > 0)
      .map((line, index) => ({ key: `r${index}`, text: line }));
  }

  async load() {
    this.isLoading = true;
    this.errorMessage = undefined;
    try {
      const rows = await getPendingMatches();
      this.matches = rows.map((row) => ({
        ...row,
        reviewLabel: `Review match ${row.name}: ${row.title} and ${row.modelName}`,
        itemsText: `${row.itemsAffected} ${row.itemsAffected === 1 ? "item" : "items"}`
      }));
      this.announcement = `${this.matches.length} ${this.matches.length === 1 ? "match" : "matches"} waiting for review.`;
    } catch (error) {
      this.matches = [];
      this.errorMessage = reduceErrors(error).join(" ");
      this.announcement = this.errorMessage;
    } finally {
      this.isLoading = false;
      this.hasLoaded = true;
    }
  }

  handleSelect(event) {
    const id = event.currentTarget.dataset.matchId;
    this.selected = this.matches.find((m) => m.id === id);
    this.lastSelectedId = id;
    this.notes = "";
    this.checkedNotice = false;
    this.serialText = "";
    this.serialHits = undefined;
    this.successMessage = undefined;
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
    this.selected = undefined;
    Promise.resolve().then(() => {
      const button = this.template.querySelector(
        `button[data-match-id="${returnTo}"]`
      );
      if (button) {
        button.focus();
      }
    });
  }

  get serialCheckDisabled() {
    return (
      this.isCheckingSerials ||
      !this.serialText ||
      this.serialText.trim().length === 0
    );
  }

  get serialSummary() {
    if (!this.serialHits) {
      return "";
    }
    const found = this.serialHits.filter((h) => h.found).length;
    return `${found} of ${this.serialHits.length} serial number results are items in our fleet.`;
  }

  handleSerialChange(event) {
    this.serialText = event.detail.value;
  }

  async handleCheckSerials() {
    if (this.serialCheckDisabled) {
      return;
    }
    this.isCheckingSerials = true;
    this.errorMessage = undefined;
    try {
      const hits = await checkSerialNumbers({ serialText: this.serialText });
      this.serialHits = hits.map((h, index) => ({
        ...h,
        key: `s${index}`,
        text: h.found
          ? `${h.serial}: ${h.assetTag}, ${h.modelName}, ${h.status}`
          : `${h.serial}: not in our fleet`
      }));
      this.announcement = this.serialSummary;
    } catch (error) {
      this.serialHits = undefined;
      this.errorMessage = reduceErrors(error).join(" ");
      this.announcement = this.errorMessage;
    } finally {
      this.isCheckingSerials = false;
    }
  }

  handleNotesChange(event) {
    this.notes = event.detail.value;
  }

  handleCheckedChange(event) {
    this.checkedNotice = event.detail.checked;
  }

  async handleConfirm() {
    if (this.confirmDisabled) {
      return;
    }
    await this.decide(async () => {
      const result = await confirmMatch({
        matchId: this.selected.id,
        notes: this.notes,
        checkedOfficialNotice: this.checkedNotice
      });
      return (
        `Confirmed ${this.selected.name}. ${result.itemsHeld} on safety hold, ` +
        `${result.reservationsCancelled} reservations cancelled, ${result.tasksCreated} follow-up tasks created.`
      );
    });
  }

  async handleReject() {
    if (this.rejectDisabled) {
      return;
    }
    await this.decide(async () => {
      await rejectMatch({ matchId: this.selected.id, notes: this.notes });
      return `Rejected ${this.selected.name}. No items changed.`;
    });
  }

  async decide(action) {
    this.isSaving = true;
    this.errorMessage = undefined;
    try {
      const message = await action();
      this.successMessage = message;
      this.selected = undefined;
      await this.load();
      this.announcement = message;
    } catch (error) {
      this.errorMessage = reduceErrors(error).join(" ");
      this.announcement = this.errorMessage;
    } finally {
      this.isSaving = false;
    }
  }
}
