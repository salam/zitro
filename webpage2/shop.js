// Translated text for the chosen language (site.js loads it); English when there is none
const T = (s) => (window.zitroT ? window.zitroT(s) : s);

// Shipping rates by country
const shippingRates = {
    'US': 99.00,
    'CA': 20.00,
    'GB': 15.00,
    'DE': 15.00,
    'FR': 15.00,
    'IT': 15.00,
    'ES': 15.00,
    'NL': 15.00,
    'BE': 15.00,
    'CH': 5.00,
    'AT': 15.00,
    'AU': 20.00,
    'NZ': 20.00,
    'JP': 20.00
};

const productPrice = 50.00;

// DOM elements
const countrySelect = document.getElementById('country');
const shippingCostEl = document.getElementById('shippingCost');
const shippingCountryEl = document.getElementById('shippingCountry');
const totalCostEl = document.getElementById('totalCost');
const orderForm = document.getElementById('orderForm');
const checkoutButton = document.getElementById('checkoutButton');
const usShippingMessage = document.getElementById('usShippingMessage');
const newsletterForm = document.getElementById('newsletterForm');
const newsletterEmail = document.getElementById('newsletterEmail');

const orderResult = document.getElementById('orderResult');

// Shows what became of an order, above the form. `text` builds the message, so it can be built again in
// another language: site.js sets <html lang> when a translation has arrived or the visitor picks a language
let orderResultText = null;
function showOrderResult(text, good) {
    orderResultText = text;
    orderResult.textContent = text();
    orderResult.classList.toggle('order-result-good', !!good);
    orderResult.classList.remove('hidden');
    orderResult.scrollIntoView({ behavior: 'smooth', block: 'center' });
}
new MutationObserver(() => {
    if (orderResultText) orderResult.textContent = orderResultText();
}).observe(document.documentElement, { attributes: true, attributeFilter: ['lang'] });

// Back from Stripe's payment page: shop.html?order=paid&session_id=… or ?order=canceled
async function showReturnFromPayment() {
    const query = new URLSearchParams(location.search);
    const outcome = query.get('order');
    if (!outcome) return;
    // A reload shouldn't show the message again
    history.replaceState(null, '', location.pathname);

    if (outcome === 'canceled') {
        showOrderResult(() => T('The payment was canceled and nothing was charged. You can order again below.'), false);
        return;
    }
    if (outcome !== 'paid') return;

    const waiting = () => T('Thank you! Your payment is on its way. As soon as it is confirmed, your Zitro will be packed.');
    try {
        const response = await fetch('order-status.php?session_id=' + encodeURIComponent(query.get('session_id') || ''));
        const data = await response.json();
        if (data.success && data.data.paid) {
            showOrderResult(() => T('Thank you! Order #{id} is paid. Your Zitro will be on its way soon.')
                .replace('{id}', data.data.orderId), true);
        } else {
            showOrderResult(waiting, true);
        }
    } catch (error) {
        console.error('Error checking the order:', error);
        showOrderResult(waiting, true);
    }
}
showReturnFromPayment();

// Calculate shipping
function calculateShipping() {
    const country = countrySelect.value;

    if (!country) {
        shippingCostEl.textContent = '$0.00';
        shippingCountryEl.textContent = '-';
        totalCostEl.textContent = '$50.00';
        checkoutButton.classList.remove('hidden');
        usShippingMessage.classList.add('hidden');
        return;
    }

    // Check if US is selected
    if (country === 'US') {
        // Hide checkout button and show US message
        checkoutButton.classList.add('hidden');
        usShippingMessage.classList.remove('hidden');
        shippingCostEl.textContent = '$0.00';
        shippingCountryEl.textContent = T('United States');
        totalCostEl.textContent = '$50.00';
        return;
    }

    // Show checkout button and hide US message for other countries
    checkoutButton.classList.remove('hidden');
    usShippingMessage.classList.add('hidden');

    const shippingCost = shippingRates[country] || 25.00; // Default for unlisted countries
    const total = productPrice + shippingCost;

    shippingCostEl.textContent = `$${shippingCost.toFixed(2)}`;
    shippingCountryEl.textContent = countrySelect.options[countrySelect.selectedIndex].text;
    totalCostEl.textContent = `$${total.toFixed(2)}`;
}

// Country selection handler
countrySelect.addEventListener('change', calculateShipping);

// Form submission
orderForm.addEventListener('submit', async (e) => {
    e.preventDefault();

    // Disable button while processing
    checkoutButton.disabled = true;
    checkoutButton.textContent = T('Processing...');

    // Collect form data
    const formData = {
        fullName: document.getElementById('fullName').value,
        email: document.getElementById('email').value,
        address: document.getElementById('address').value,
        city: document.getElementById('city').value,
        state: document.getElementById('state').value,
        zip: document.getElementById('zip').value,
        country: countrySelect.value,
        device: orderForm.querySelector('input[name="device"]:checked').value
    };

    const shippingCost = shippingRates[formData.country] || 25.00;
    const totalCost = productPrice + shippingCost;

    try {
        // Submit order to backend
        const response = await fetch('submit-order.php', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                ...formData,
                productPrice: productPrice,
                shippingCost: shippingCost,
                totalCost: totalCost
            })
        });

        const data = await response.json();

        if (data.success) {
            // With Stripe set up on the server, the buyer pays right away on Stripe's page
            if (data.data.checkoutUrl) {
                window.location.href = data.data.checkoutUrl;
                return;
            }

            // No payment page: the order is stored, and payment is arranged by e-mail
            alert(T('Order received!\n\nOrder ID: #{id}\nTotal: {total}\n\nWe\'ll contact you at {email} for payment details.')
                .replace('{id}', data.data.orderId).replace('{total}', '$' + totalCost.toFixed(2))
                .replace('{email}', formData.email));

            // Reset form
            orderForm.reset();
            calculateShipping();
        } else {
            alert(T('Error: {message}').replace('{message}', data.message));
        }

        // Reset button
        checkoutButton.disabled = false;
        checkoutButton.textContent = T('Proceed to Payment');

    } catch (error) {
        console.error('Error submitting order:', error);
        alert(T('An error occurred. Please try again.'));

        // Reset button
        checkoutButton.disabled = false;
        checkoutButton.textContent = T('Proceed to Payment');
    }
});

// Newsletter subscription
newsletterForm.addEventListener('submit', async (e) => {
    e.preventDefault();

    const email = newsletterEmail.value;
    const submitBtn = newsletterForm.querySelector('button[type="submit"]');
    const originalText = submitBtn.textContent;

    // Disable button and show loading state
    submitBtn.disabled = true;
    submitBtn.textContent = T('Subscribing...');

    try {
        const response = await fetch('subscribe.php', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ email })
        });

        const data = await response.json();

        if (data.success) {
            // Show success feedback
            newsletterEmail.value = '';
            newsletterEmail.placeholder = T('Thanks for subscribing!');

            setTimeout(() => {
                newsletterEmail.placeholder = 'your@email.com';
                submitBtn.disabled = false;
                submitBtn.textContent = originalText;
            }, 3000);
        } else {
            alert(T('Error: {message}').replace('{message}', data.message));
            submitBtn.disabled = false;
            submitBtn.textContent = originalText;
        }
    } catch (error) {
        console.error('Error subscribing to newsletter:', error);
        alert(T('Failed to subscribe. Please try again.'));
        submitBtn.disabled = false;
        submitBtn.textContent = originalText;
    }
});

// Mobile navigation, scroll reveals, and widget parallax live in site.js.
