import { LightningElement } from "lwc";
import getAccess from "@salesforce/apex/CheckoutLwcController.getAccess";
import { reduceErrors } from "c/errorUtils";

/**
 * The migration switch. Users with the CareLoop_LWC_Checkout custom permission get the new
 * checkout component; everyone else gets the legacy Visualforce page. Rolling back means
 * removing the CareLoop LWC Checkout Pilot permission set: no deployment needed.
 */
export default class CheckoutRouter extends LightningElement {
  access;
  errorMessage;

  async connectedCallback() {
    try {
      this.access = await getAccess();
    } catch (error) {
      this.errorMessage = reduceErrors(error).join(" ");
    }
  }

  get useLwc() {
    return this.access?.useLwc === true;
  }

  get useLegacy() {
    return this.access && this.access.useLwc !== true;
  }
}
