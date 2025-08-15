require 'selenium-webdriver'

# Chrome options to look more like a real browser
options = Selenium::WebDriver::Chrome::Options.new
options.add_argument('--disable-blink-features=AutomationControlled') # removes "selenium" fingerprint
options.add_argument('--start-maximized')
options.add_argument('--no-sandbox')
options.add_argument('--disable-dev-shm-usage')

# Optional: Use a real-looking User-Agent
options.add_argument('user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/115 Safari/537.36')

# Start Chrome
driver = Selenium::WebDriver.for :chrome, options: options

begin
  driver.navigate.to "https://uae.yallamotor.com/used-cars/search"
  
  # Wait for Cloudflare JS challenge to finish (usually a few seconds)
  sleep 10
  
  puts driver.page_source # Print first 500 chars
ensure
  driver.quit
end
