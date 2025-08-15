require 'net/http'
require 'uri'
require 'json'
require 'nokogiri'
require 'time'
require 'zlib'
require 'stringio'
require 'open3'
require 'brotli'
require 'selenium-webdriver'

class CompleteYallaMotorScraper
    def initialize(base_url)
        puts "in function initialize"
        @base_url = base_url || "https://uae.yallamotor.com/used-cars/search"
    @headers = {
      'User-Agent' => 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
    }
  end

  def run
    puts "in function run"
    driver = create_selenium_driver
    begin
      cars_map = scrape_all_pages_with_driver(driver)
      base = "https://uae.yallamotor.com"
      car_urls = cars_map.map { |href, _data| href.start_with?('http') ? href : base + href }
      puts "\nTotal unique car URLs collected: #{car_urls.length}"

      details = extract_multiple_cars_via_selenium(driver, car_urls, 1.0)
      filename = save_car_details_to_json(details)
      puts "\nComplete. JSON written to: #{filename}"
    ensure
      driver.quit rescue nil
    end
  end

  def create_selenium_driver
    puts "in function create_selenium_driver"
    options = Selenium::WebDriver::Chrome::Options.new
    
    # Anti-detection measures
    options.add_argument('--disable-blink-features=AutomationControlled')
    options.add_argument('--disable-web-security')
    options.add_argument('--disable-features=VizDisplayCompositor')
    options.add_argument('--start-maximized')
    options.add_argument('--no-sandbox')
    options.add_argument('--disable-dev-shm-usage')
    options.add_argument('--disable-gpu')
    options.add_argument('--remote-debugging-port=9222')
    options.add_argument('--headless=new')  # Try without headless mode
    
    # More realistic User-Agent
    user_agent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
    options.add_argument("--user-agent=#{user_agent}")
    
    # Additional preferences to avoid detection
    prefs = {
      'profile.default_content_setting_values.notifications' => 2,
      'profile.managed_default_content_settings.images' => 2
    }
    options.add_preference(:prefs, prefs)
    
    Selenium::WebDriver::Chrome::Service.driver_path = ENV['CHROMEDRIVER_PATH'] if ENV['CHROMEDRIVER_PATH']
    driver = Selenium::WebDriver.for(:chrome, options: options)
    
    # Execute script to remove webdriver property
    driver.execute_script("Object.defineProperty(navigator, 'webdriver', {get: () => undefined})")
    
    driver
  end

  def wait_for_dom_ready(driver)
    puts "in function wait_for_dom_ready"
    wait = Selenium::WebDriver::Wait.new(timeout: 20)
    begin
      wait.until { driver.execute_script('return document.readyState') == 'complete' }
    rescue Selenium::WebDriver::Error::TimeoutError
    end
  end

  def scrape_all_pages_with_driver(driver)
    puts "in function scrape_all_pages_with_driver"
    all_unique_cars = {}
    page_index = 1
    
    loop do
      # Construct URL for current page
      if page_index == 1
        page_url = @base_url
      else
        page_url = "#{@base_url}?page=#{page_index}"
      end
      
      puts "\n" + "="*50
      puts "Scraping page #{page_index}: #{page_url}"
      puts "="*50
      
      # Navigate to the page
      driver.navigate.to(page_url)
      wait_for_dom_ready(driver)
      
      body = driver.page_source
      puts "Response received (#{body.length} bytes). Parsing HTML..."
      doc = Nokogiri::HTML(body)
      page_cars = extract_list_links_from_doc(doc)
      
      if page_cars.empty?
        puts "No cars found on page #{page_index}. Stopping."
        break
      end
      
      new_cars_count = 0
      page_cars.each do |href, car_data|
        unless all_unique_cars.key?(href)
          all_unique_cars[href] = car_data
          new_cars_count += 1
        end
      end
      
      puts "Found #{page_cars.length} cars on page #{page_index}, #{new_cars_count} new unique cars"
      puts "Total unique cars so far: #{all_unique_cars.length}"

      # Stop if no new cars found (indicates we've reached the end or duplicate pages)
      if new_cars_count == 0
        puts "No new cars found on page #{page_index}. Stopping pagination."
        break
      end
      
      page_index += 1
      sleep 1
    end
    all_unique_cars
  end

  def extract_multiple_cars_via_selenium(driver, car_urls, delay = 1.0) 
    puts "in function extract_multiple_cars_via_selenium"
    @driver = driver
    
    results = []
    
          car_urls.each_with_index do |target_url, index|
        puts "\nProcessing car #{index + 1}/#{car_urls.length}: #{target_url}"
        begin
          # Use natural clicking to avoid Cloudflare blocking
          car_data = get_car_details_by_clicking_natural(driver, target_url)
        
        puts "Extracted data for #{target_url}:"
        car_data.each { |k, v| puts "  #{k}: #{v}" }
        puts "-" * 40
        
        results << car_data
      rescue => e
        puts "Error processing #{target_url}: #{e.message}"
        error_data = create_empty_car_data(target_url)
        error_data['error'] = e.message
        results << error_data
      end
      
      if delay > 0 && index < car_urls.length - 1
        sleep(delay)
      end
    end
    
    results
  end

  def get_car_details_by_clicking_natural(driver, target_url)
    puts "in function get_car_details_by_clicking_natural"
    
    # Navigate back to listing page first
    driver.navigate.to(@base_url)
    wait_for_dom_ready(driver)
    
    # Try to find the car link on current page and click it
    max_pages_to_search = 3
    pages_searched = 0
    
    while pages_searched < max_pages_to_search
      # Look for the target URL on current page
      car_id = target_url.split('/').last.split('-').last
      puts "Looking for car ID: #{car_id}"
      
      # Try multiple selectors to find the car link
      selectors = [
        "a[href*='#{car_id}']",
        "a.uc-img[href*='#{car_id}']", 
        "a.black-link[href*='#{car_id}']"
      ]
      
      car_links = []
      selectors.each do |selector|
        car_links = driver.find_elements(css: selector)
        puts "Selector '#{selector}' found #{car_links.length} links"
        break if car_links.any?
      end
      
      if car_links.any?
        puts "Found car link on page, clicking it..."
        car_link = car_links.first
        
        # Scroll to the link and click it using JavaScript to bypass overlays
        driver.execute_script("arguments[0].scrollIntoView(true);", car_link)
        sleep(2)
        
        # Use JavaScript click to bypass any overlay elements
        driver.execute_script("arguments[0].click();", car_link)
        wait_for_dom_ready(driver)
        sleep(3)
        
        # Get page source and save for debugging
        body = driver.page_source
        
        # Check if we're blocked
        if body.include?('Cloudflare') || body.include?('blocked') || body.include?('Access denied')
          puts "WARNING: Natural clicked page appears to be blocked"
          error_data = create_empty_car_data(target_url)
          error_data['error'] = "Cloudflare blocked even with natural clicking"
          return error_data
        else
          puts "SUCCESS: Natural clicked page appears to be a real car detail page!"
        end
        
        # Extract data from the car detail page
        doc = Nokogiri::HTML(body)
        car_data = create_empty_car_data(target_url)
        
        # Debug: Print some basic page info
        puts "Page title: #{doc.title}"
        puts "Page has #{doc.css('*').length} total elements"
        puts "Found #{doc.css('h1').length} h1 elements"
        
        car_data['_temp_id'] = extract_car_id_from_url(target_url)
        extract_from_structured_data(doc, car_data)
        extract_basic_info_from_meta(doc, car_data)
        extract_price(doc, car_data)
        extract_specifications(doc, car_data)
        car_data['seller_phone'] = extract_mobile_number_with_requests(car_data['_temp_id'], driver)
        car_data['images'] = extract_pictures(doc)
        
        # Navigate back to listings for next car
        driver.navigate.back
        wait_for_dom_ready(driver)
        sleep(2)
        
        return map_to_database_schema(car_data)
      else
        puts "Car not found on current page, trying next page..."
        # Try to go to next page
        next_button = driver.find_elements(css: 'a.next.available').first
        if next_button
          puts "Clicking next page button..."
          next_button.click
          wait_for_dom_ready(driver)
          sleep(3)
          pages_searched += 1
        else
          puts "No next button found, stopping search"
          break
        end
      end
    end
    
    # Fallback: if we can't find the car by clicking, return error
    puts "Could not find car link after searching #{pages_searched} pages"
    error_data = create_empty_car_data(target_url)
    error_data['error'] = "Car link not found on listing pages after #{pages_searched} pages"
    return error_data
  end

  def extract_list_links_from_doc(doc)
    puts "in function extract_list_links_from_doc"
    page_cars = {}
    anchors = doc.css('a.black-link').to_a
    anchors += doc.css('a[href]').to_a
                  .select { |a| href = a['href']; href && href.match(%r{/(?:used-cars|used_cars)/.+-\d+$}) }
    anchors.each do |a|
      href = a['href']
      next if href.nil? || href.empty?
      text = a.text.to_s.strip
      page_cars[href] = { 'text' => text, 'href' => href } unless page_cars.key?(href)
    end
    page_cars
  end

  #3###################################
  def scrape_page(url, retries = 3)
    puts "in function scrape_page"
    # Scrape a single list page and return unique cars and status code
    attempt = 0
    code = nil
    body = nil

    while attempt < retries
      begin
        code, body = fetch_html(url)
        if code == 200 && body && !body.empty?
          break
        else
          puts "Attempt #{attempt + 1}: Failed to retrieve page #{url}. Status code: #{code}"
          # No browser fallback (disabled)
          sleep(2 ** attempt) if attempt < retries - 1
        end
      rescue => e
        puts "Attempt #{attempt + 1}: Error retrieving page #{url}: #{e.message}"
        sleep(2 ** attempt) if attempt < retries - 1
      ensure
        attempt += 1 unless code == 200
      end
    end

    unless code == 200
      final_code = code || 0
      puts "All attempts failed for page #{url}. Final status code: #{final_code}"
      return {}, final_code
    end

    puts "Response received (#{body.length} bytes). Parsing HTML..."
    doc = Nokogiri::HTML(body)
    all_divs = doc.css('div')
    puts "Found #{all_divs.length} div elements. Searching for cars..."
    page_cars = {}
    
    all_divs.each do |div|
      if div.text.include?('AED')
        black_link = div.css('a.black-link').first
        if black_link
          href = black_link['href'] || 'No href'
          text = black_link.text.strip
          
          puts "Found car: #{text} -> #{href}" # Debug print
          
          unless page_cars.key?(href)
            page_cars[href] = {
              'text' => text,
              'href' => href
            }
            puts "  Added as new unique car" # Debug print
          else
            puts "  Skipped (duplicate)" # Debug print
          end
        end
      end
    end
    
    return page_cars, 200
  end

  def create_empty_car_data(url)
    puts "in function create_empty_car_data"
    {
      'ad_city' => '',
      'ad_city_area' => '',
      'ad_description' => '',
      'ad_url' => url,
      'ad_dealer_name' => '',
      'ad_dealer_url' => '',
      'service_history' => '',
      'drive_type' => '',
      'regional_specs' => '',
      'num_previous_owners' => '',
      'num_cylinders' => '',
      'accident_history' => '',
      'after_market_modifications' => '',
      'manufacturer' => '',
      'model' => '',
      'item_condition' => '',
      'fuel_type' => '',
      'main_image' => '',
      'transmission' => '',
      'color' => '',
      'body_type' => '',
      'model_year' => '',
      'num_doors' => nil,
      'seating_capacity' => nil,
      'interior_color' => '',
      'engine_type' => '',
      'engine_displacement' => nil,
      'mileage_type' => 'km',
      'mileage_value' => nil,
      'mileage_unit' => 'km',
      'price' => nil,
      'availability' => 'available',
      'price_currency' => 'AED',
      'vehicle_name' => '',
      'seller_first_name' => '',
      'seller_last_name' => '',
      'seller_phone' => '',
      'seller_email' => '',
      'market' => 0,
      'vehicle_id' => '',
      'images' => [],
      'original_site' => 'yallamotor',
      'features' => {},
      'engine_capacity' => nil,
      '_temp_trim_version' => '',
      '_temp_id' => 0
    }
  end

  def map_to_database_schema(car_data)
    puts "in function map_to_database_schema"
    car_data['main_image'] = car_data['images'].first if car_data['images'] && !car_data['images'].empty?
    name_parts = [car_data['manufacturer'], car_data['model'], car_data['_temp_trim_version']].reject(&:empty?)
    car_data['vehicle_name'] = name_parts.join(' ')
    car_data['vehicle_id'] = car_data['_temp_id'].to_s
    car_data['model_year'] = car_data['model_year'].to_s if car_data['model_year']
    current_time = Time.now
    car_data['created_at'] = current_time
    car_data['updated_at'] = current_time
    car_data.keys.select { |k| k.start_with?('_temp_') }.each { |k| car_data.delete(k) }
    car_data
  end

  def extract_car_id_from_url(url)
    puts "in function extract_car_id_from_url"
    match = url.match(/-(\d+)$/)
    puts "match: #{match}"
    match ? match[1].to_i : 0
  end

  def extract_basic_info_from_meta(doc, car_data)
    puts "in function extract_basic_info_from_meta"
    h1 = doc.css('h1.font24').first
    if h1
      h1_text = h1.text.strip
      h1_parts = h1_text.split.reject { |w| w.downcase =~ /\A(new|old|used|car)\z/ }

      year = nil
      if !h1_parts.empty? && h1_parts.last.match?(/^\d{4}$/)
        year = h1_parts.last.to_i
        h1_parts = h1_parts[0..-2]
      end

      car_data['manufacturer'] = h1_parts[0] if h1_parts.length > 0
      car_data['model'] = h1_parts[1] if h1_parts.length > 1
      car_data['_temp_trim_version'] = h1_parts[2..-1].join(' ') if h1_parts.length > 2
      car_data['model_year'] = year.to_i if year
    end
  end

  def extract_price(doc, car_data)
    puts "in function extract_price"
    price_element = doc.css('span.font28.font-b').first
    if price_element
      price_text = price_element.text.gsub(',', '').strip
      price_digits = price_text.gsub(/[^\d]/, '')
      car_data['price'] = price_digits.to_i if !price_digits.empty?
    end
    car_data['price'] ||= 0
  end

  def extract_specifications(doc, car_data)
    extract_vehicle_highlights(doc, car_data)
    extract_car_details_table(doc, car_data)
  end

  def extract_vehicle_highlights(doc, car_data)
    puts "in function extract_vehicle_highlights"
    highlight_boxes = doc.css('div.box1')
    puts "Found #{highlight_boxes.length} highlight boxes"
    highlight_boxes.each do |box|
      label_element = box.css('div.font10.color-gray.text-center').first
      value_element = box.css('div.font14.text-center.font-b.m2t, div.font14.text-center.font-b.m2t.color-blue').first
      next unless label_element && value_element

      label = label_element.text.strip.downcase
      value = value_element.text.strip
      next if value.empty?

      if label.include?('model year') && car_data['model_year'].to_s.empty?
        car_data['model_year'] = value.to_i
      elsif label.include?('kilometers') && car_data['mileage_value'].to_s.empty?
        mileage_match = value.match(/(\d{1,3}(?:,\d{3})*)/)
        car_data['mileage_value'] = mileage_match[1].gsub(',', '').to_i if mileage_match
      elsif label.include?('transmission') && car_data['transmission'].empty?
        car_data['transmission'] = value
      elsif label.include?('fuel type') && car_data['fuel_type'].empty?
        car_data['fuel_type'] = value
      elsif label.include?('exterior color') && car_data['color'].empty?
        car_data['color'] = value
      elsif label.include?('regional specs') && car_data['regional_specs'].empty?
        car_data['regional_specs'] = value
      end
    end
  end

  def extract_car_details_table(doc, car_data)
    puts "in function extract_car_details_table"
    detail_rows = doc.css('div.row.is-m.is-compact')
    puts "Found #{detail_rows.length} detail rows"
    
    detail_rows.each do |row|
      label_col = row.css('div.col.is-7.p0').first
      value_col = row.css('div.col.is-5.p0.font-b').first
      
      if label_col && value_col
        label = label_col.text.strip.downcase
        value = value_col.text.strip
        
        next if value.empty? || label.empty?
        
        if label.include?('model year') && car_data['model_year'].to_s.empty?
          car_data['model_year'] = value.to_i
        elsif label.include?('kilometers') && car_data['mileage_value'].to_s.empty?
          mileage_match = value.match(/(\d{1,3}(?:,\d{3})*)/)
          if mileage_match
            car_data['mileage_value'] = mileage_match[1].gsub(',', '').to_i
          end
        elsif label.include?('engine capacity') && car_data['engine_capacity'].to_s.empty?
          engine_match = value.match(/(\d+)/)
          if engine_match
            car_data['engine_capacity'] = engine_match[1].to_i
          end
        elsif label.include?('transmission') && car_data['transmission'].empty?
          car_data['transmission'] = value
        elsif label.include?('fuel type') && car_data['fuel_type'].empty?
          car_data['fuel_type'] = value
        end
      end
    end
  end

  # ====== Structured data extraction (JSON-LD / Next.js) ======
  def extract_from_structured_data(doc, car_data)
    scripts = doc.css('script[type="application/ld+json"]').to_a
    puts "in function extract_from_structured_data"
    puts "Found #{scripts.length} JSON-LD scripts"
    scripts.each do |script|
      begin
        json_text = script.text
        next if json_text.nil? || json_text.strip.empty?
        data = JSON.parse(json_text) rescue nil
        next if data.nil?
        objects = data.is_a?(Array) ? data : [data]
        objects.each do |obj|
          next unless obj.is_a?(Hash)
          types = Array(obj['@type']).map { |t| t.to_s.downcase }
          next unless (types & ['product', 'car', 'vehicle']).any?

          name = obj['name']
          brand = obj['brand']
          brand_name = brand.is_a?(Hash) ? brand['name'] : brand
          model = obj['model'] || obj['vehicleModel']
          year = obj['modelDate'] || obj['vehicleModelDate'] || obj['productionDate']

          car_data['manufacturer'] = brand_name.to_s.strip unless blank?(car_data['manufacturer']) || blank?(brand_name)
          car_data['model'] = model.to_s.strip if blank?(car_data['model']) && model
          if blank?(car_data['_temp_trim_version']) && name
            trimmed = name.to_s
            [car_data['manufacturer'], car_data['model']].each do |part|
              trimmed = trimmed.gsub(/\b#{Regexp.escape(part.to_s)}\b/i, '').strip unless blank?(part)
            end
            car_data['_temp_trim_version'] = trimmed.strip unless trimmed.empty?
          end
          car_data['model_year'] = year.to_i if blank?(car_data['model_year']) && year

          offers = obj['offers']
          offers = offers.first if offers.is_a?(Array)
          if offers.is_a?(Hash)
            price = offers['price'] || offers.dig('priceSpecification', 'price')
            currency = offers['priceCurrency'] || offers.dig('priceSpecification', 'priceCurrency')
            car_data['price'] = price.to_i if car_data['price'].to_i == 0 && price
            car_data['price_currency'] = currency if blank?(car_data['price_currency']) && currency
          end

          images = obj['image']
          if images
            images = [images] unless images.is_a?(Array)
            images.each do |img|
              url = img.is_a?(Hash) ? img['url'] : img
              next unless url.is_a?(String) && url.start_with?('http')
              car_data['images'] << url unless car_data['images'].include?(url)
            end
          end

          color = obj['color']
          car_data['color'] = color.to_s.strip unless blank?(car_data['color']) || blank?(color)

          odo = obj['mileageFromOdometer']
          if odo.is_a?(Hash)
            val = odo['value'] || odo['@value']
            car_data['mileage_value'] = val.to_i if car_data['mileage_value'].to_i == 0 && val
            unit = odo['unitText'] || odo['unitCode']
            car_data['mileage_unit'] = unit if unit
          elsif odo.is_a?(Numeric)
            car_data['mileage_value'] = odo.to_i if car_data['mileage_value'].to_i == 0
          end
        end
      rescue => e
        next
      end
    end

    next_data = doc.at_css('script#__NEXT_DATA__') || doc.at_css('script[id="__NEXT_DATA__"]')
    if next_data
      begin
        data = JSON.parse(next_data.text)
        listing = find_deep_hash_with_keys(data, %w[id price year])
        if listing
          car_data['model_year'] = listing['year'].to_i if blank?(car_data['model_year']) && listing['year']
          car_data['price'] = listing['price'].to_i if car_data['price'].to_i == 0 && listing['price']
          car_data['price_currency'] = listing['currency'] if blank?(car_data['price_currency']) && listing['currency']
          car_data['manufacturer'] = listing['make'] if blank?(car_data['manufacturer']) && listing['make']
          car_data['model'] = listing['model'] if blank?(car_data['model']) && listing['model']
          car_data['_temp_trim_version'] = listing['trim'] if blank?(car_data['_temp_trim_version']) && listing['trim']
          imgs = listing['images'] || listing['gallery'] || listing['pictures']
          if imgs.is_a?(Array)
            imgs.each do |url|
              next unless url.is_a?(String) && url.start_with?('http')
              car_data['images'] << url unless car_data['images'].include?(url)
            end
          end
        end
      rescue => e
      end
    end
  end

  def blank?(value)
    value.nil? || (value.respond_to?(:empty?) && value.empty?)
  end

  def find_deep_hash_with_keys(obj, keys)
    return nil if obj.nil?
    if obj.is_a?(Hash)
      has_all = keys.all? { |k| obj.key?(k) }
      return obj if has_all
      obj.each_value do |v|
        found = find_deep_hash_with_keys(v, keys)
        return found if found
      end
    elsif obj.is_a?(Array)
      obj.each do |v|
        found = find_deep_hash_with_keys(v, keys)
        return found if found
      end
    end
    nil
  end

  def extract_mobile_number_with_requests(car_id, driver)
    puts "Extracting phone number for car ID #{car_id}"
    return '' if car_id.to_i <= 0 || driver.nil?

    wait = Selenium::WebDriver::Wait.new(timeout: 10)
    
    begin
      # Try multiple selectors to find WhatsApp button
      selectors = [
        "button.whatsappbtn[data-id='#{car_id}']",
        'button.whatsappbtn',
        'button.whatsapp-btn-uc', 
        'button[id="btn_whatsapp"]',
        'button[data-whatsapp-tracking="true"]',
        '.whatsapp-btn-uc',
        'button[aria-label="whatsapp"]',
        'button.btn_whatsapp'
      ]
      
      button = nil
      selectors.each do |selector|
        begin
          button = wait.until { driver.find_element(css: selector) }
          puts "Found WhatsApp button with selector: #{selector}"
          break
        rescue Selenium::WebDriver::Error::TimeoutError
          next
        end
      end
      
      return '' unless button

      # Scroll into view to avoid sticky headers blocking
      driver.execute_script("arguments[0].scrollIntoView({block: 'center'});", button)
      sleep(0.5)

      # Remove any overlays or sticky headers that might block the click
      blocking_selectors = [".sticky-header", ".overlay", ".cookie-banner", ".modal-backdrop"]
      blocking_selectors.each do |sel|
        driver.find_elements(css: sel).each do |el|
          driver.execute_script("arguments[0].style.display = 'none';", el)
        end
      end

      # Ensure button is clickable
      wait.until { button.displayed? && button.enabled? }

      # Get current window handles before clicking
      original_windows = driver.window_handles

      # Try normal click first, fallback to JS click
      begin
        button.click
      rescue Selenium::WebDriver::Error::ElementClickInterceptedError
        puts "⚠️ Normal click intercepted — using JS click"
        driver.execute_script("arguments[0].click();", button)
      end

      sleep(2) # Wait for potential new window or popup

      # Check if a new window/tab opened with WhatsApp URL
      new_windows = driver.window_handles
      if new_windows.length > original_windows.length
        # Switch to new window and extract phone from URL
        new_window = (new_windows - original_windows).first
        driver.switch_to.window(new_window)
        
        current_url = driver.current_url
        puts "WhatsApp URL opened: #{current_url[0..100]}..."
        
        phone_number = nil
        if current_url.include?('api.whatsapp.com') && current_url.include?('phone=')
          if current_url =~ /phone=([^&]+)/
            encoded_phone = $1
            require 'uri'
            phone_number = URI.decode_www_form_component(encoded_phone)
            puts "📞 Extracted phone from URL: #{phone_number}"
          end
        end
        
        # Close WhatsApp window and return to original
        driver.close
        driver.switch_to.window(original_windows.first)
        
        return phone_number if phone_number && !phone_number.empty?
      end

      # If no new window, try to find phone number in popup or modal
      phone_selectors = [
        ".phone-number", 
        ".whatsapp-popup .number", 
        ".modal .phone",
        "[data-phone]",
        ".contact-phone"
      ]
      
      phone_selectors.each do |phone_sel|
        begin
          phone_el = wait.until do
            el = driver.find_elements(css: phone_sel).first
            el if el&.displayed?
          end
          
          if phone_el
            number = phone_el.text.strip
            number.gsub!(/[^\d+]/, "") # keep only digits and "+"
            if number.length > 5 # Basic validation
              puts "📞 Extracted phone from popup: #{number}"
              return number
            end
          end
        rescue Selenium::WebDriver::Error::TimeoutError
          next
        end
      end

      # Fallback: try to extract from button attributes
      ['data-phone', 'data-whatsapp', 'onclick', 'href'].each do |attr|
        attr_value = button.attribute(attr)
        if attr_value && attr_value.include?('phone=')
          if attr_value =~ /phone=([^&\s'"]+)/
            encoded_phone = $1
            require 'uri'
            phone_number = URI.decode_www_form_component(encoded_phone)
            puts "📞 Extracted phone from #{attr}: #{phone_number}"
            return phone_number
          end
        end
      end

      puts "❌ No phone number found after clicking WhatsApp button"
      return ''

    rescue Selenium::WebDriver::Error::TimeoutError
      puts "❌ Timeout: WhatsApp button not found for car #{car_id}"
      return ''
    rescue => e
      puts "❌ Error extracting WhatsApp number for car #{car_id}: #{e.message}"
      return ''
    end
  end
  

  def extract_pictures(doc)
    pictures = []
    
    slick_divs = doc.css('div.img-nav-ym[data-src]')
    
    slick_divs.each do |div|
      src = div['data-src']
      if src && src.start_with?('http') && !pictures.include?(src)
        pictures << src
      end
    end
    
    if pictures.empty?
      slick_img_divs = doc.css('div.img-nav-ym')
      slick_img_divs.each do |div|
        img = div.css('img').first
        if img
          src = img['src'] || img['data-src']
          if src && src.start_with?('http') && !pictures.include?(src)
            pictures << src
          end
        end
      end
    end
    
    return pictures
  end

  # ===== Output =====

  def save_car_details_to_json(car_details, filename = nil)
    puts "in function save_car_details_to_json"
    filename ||= begin
      timestamp = Time.now.strftime('%Y%m%d_%H%M%S')
      "car_details_#{timestamp}.json"
    end
    File.open(filename, 'w') { |f| f.write(JSON.pretty_generate(car_details)) }
    puts "Car details saved to: #{filename}"
    puts "Total records saved: #{car_details.length}"
    filename
  end

  # ===== HTTP helpers =====

  def fetch_html(url)
    puts "in function fetch_html"
    # Use the same driver that successfully scraped the listing pages
    if @driver
      puts "Reusing existing driver for car details"
      return fetch_html_with_existing_driver(url, @driver)
    else
      bcode, bbody = fetch_html_via_browser(url)
      return [bcode, bbody] if bcode == 200 && bbody && !bbody.empty?
    end
  end
  
  def fetch_html_with_existing_driver(url, driver)
    puts "in function fetch_html_with_existing_driver"
    begin
      # Add longer delay to avoid detection
      sleep(rand(5..10))
      
      driver.navigate.to(url)
      wait_for_dom_ready(driver)
      
      # Additional wait for dynamic content
      sleep(2)
      
      html = driver.page_source
      
      # Check if we got blocked by Cloudflare
      if html.include?('Cloudflare') && html.include?('blocked')
        puts "WARNING: Cloudflare blocked the request"
        return [403, html]
      end
      
      return [200, html]
    rescue => e
      puts "Error fetching with existing driver: #{e.message}"
      return [0, '']
    end
  end

  def fetch_html_via_browser(url)
    puts "in function fetch_html_via_browser"
    # Use the improved driver configuration
    driver = create_selenium_driver
    begin
      # Prime domain and set cookies if provided
      driver.navigate.to(@base_url)
      if @cookie_str && !@cookie_str.empty?
        @cookie_str.split(/;\s*/).each do |pair|
          name, value = pair.split('=', 2)
          next if name.nil? || value.nil?
          begin
            driver.manage.add_cookie(name: name, value: value)
          rescue => _
          end
        end
        driver.navigate.refresh
      end

      # Add random delay to avoid detection
      sleep(rand(2..5))
      
      driver.navigate.to(url)
      wait_for_dom_ready(driver)
      
      # Additional wait for dynamic content
      sleep(3)

      # Incremental scroll to trigger lazy loading
      last_height = driver.execute_script('return document.body.scrollHeight') rescue nil
      max_scrolls = 20
      performed = 0
      while performed < max_scrolls
        driver.execute_script('window.scrollTo(0, document.body.scrollHeight);') rescue nil
        sleep 0.75
        new_height = driver.execute_script('return document.body.scrollHeight') rescue last_height
        break if new_height == last_height
        last_height = new_height
        performed += 1
      end
      html = driver.page_source
      
      # Check if we got blocked by Cloudflare
      if html.include?('Cloudflare') && html.include?('blocked')
        puts "WARNING: Cloudflare blocked the request"
        return [403, html]
      end
      
      return [200, html]
    rescue => e
      puts "Browser fetch failed for #{url}: #{e.message}"
      return [0, '']
    ensure
      driver.quit rescue nil
    end
  end
end

if __FILE__ == $0
  start_url = ARGV[0] || 'https://uae.yallamotor.com/used-cars/search'
#   cookie_str = ENV['YALLAMOTOR_COOKIE'] || 'ahoy_visitor=d86beb9f-852e-4216-9a2e-d968d842a14e; ahoy_track=true; locale=en; place_id=1; request_os=OS+X+10.15.7; request_headers_accept=text%2Fhtml%2Capplication%2Fxhtml%2Bxml%2Capplication%2Fxml%3Bq%3D0.9%2Cimage%2Favif%2Cimage%2Fwebp%2Cimage%2Fapng%2C*%2F*%3Bq%3D0.8%2Capplication%2Fsigned-exchange%3Bv%3Db3%3Bq%3D0.7; _gcl_au=1.1.258073922.1754483735; conv_geoip=103.150.242.134,93093,93118,93121; _fbp=fb.1.1754483741253.676474908107416562; _ym_uid=1754483742375807484; _ym_d=1754483742; _algaraj_sessions_v2=BAh7CEkiD3Nlc3Npb25faWQGOgZFVEkiJTlmNWFhZTM3ZTM4NGNmNzk3OGY4ZTU1ODhlMmNiMTAwBjsAVEkiEF9jc3JmX3Rva2VuBjsARkkiMXU5eXFkaTJMR2VOUzhmWlhLbkVSdERYMlBZTFRUWlRVQXpDakQ5Y0NyQkE9BjsARkkiFGFpX3NlYXJjaF90b2tlbgY7AEZJIiVmMjVmMzQ1YzU2NGY0YjZlZGE0YzJjYTY3MzZhYTAwNwY7AEY%3D--a014ffb3403514fbabdd746737c9b5b801a8adf2; truvid_protected={"val":"f","level":0,"geo":"PK","timestamp":1754546766}; locale=en; NEXT_LOCALE=en; g_state={"i_t":1755065207085,"i_l":0}; ahoy_visit=b1203ad6-ce2d-430c-b5b6-cf375755f561; _ym_isad=2; _clck=z3ycav%7C2%7Cfyf%7C0%7C2044; _gid=GA1.2.418972509.1755068307; conv_person={"$visitNum":14,"$fvDate":1754483734,"$lvDate":1755069284}; _ga=GA1.1.1436127805.1754483735; cf_clearance=A2sd_XT72YdhdWNqx205qGHIWVazbdFZjYVsM1qWSIw-1755071478-1.2.1.1-gm089R0uWwEJrFtKvlDIjxtV1mWMsuvmmiglteuTyK.T.MBJux_HTY.OsQ1NMSER4ju4BcqyvtmZ4dr2DwKI_gjCjuguLf2WETDJub1CvtbvpqTUfy2oxfWxoGFLwroRAwpKNXiPu.GjBAdzCv6EelWbnDPEYbgJAY2SaYQnppYmmYo0ldq.yrtu7SNnh7liTmuJRCgYgBlxZHR1mTAn5sUdQyEQK_T8CY8GuWHsLy8; _ga_Z4BKRB33P3=GS2.1.s1755071476$o16$g1$t1755071478$j58$l0$h0; _ym_visorc=w; conv_session={"start":1755071477,"shown":[],"startUrl":"https://uae.yallamotor.com/used-cars/search","referrer":"","expires":1755073278,"isNew":true,"pageViews":1}; _ga_DR2E221P2L=GS2.1.s1755071476$o17$g1$t1755071478$j58$l0$h0; _clsk=1s235nw%7C1755071479600%7C1%7C1%7Cn.clarity.ms%2Fcollect; __gads=ID=034b8a13c8eb3c9b:T=1754483744:RT=1755071479:S=ALNI_MZE4O4bqh9C_IicKkRLtWpAqweI9w; __gpi=UID=0000124607386c4a:T=1754483744:RT=1755071479:S=ALNI_Ma_-ABMQtTIlqkZT24Uvf9H0JYCsQ; __eoi=ID=8bf2c3aa483502f8:T=1754483744:RT=1755071479:S=AA-Afjap5PiezkX_5ty7w69X-L6I; FCNEC=%5B%5B%22AKsRol-H3Mgvc3GRz4KTxoiwNQAv2ACvrRmwgcY-1dYjwxHyvMkecWSp1PTC0k79PynbF_Pj9yJvTH334SknquRx2x27Xf2FzS-jwDF9TroKt4D8LrfOxA8meV0m4mVEISYpSYO3pFEWD6lD4sLKiBBe8nm1nqpBcQ%3D%3D%22%5D%5D'
  puts "Starting URL: #{start_url}"
  scraper = CompleteYallaMotorScraper.new(start_url)
  scraper.run
end


