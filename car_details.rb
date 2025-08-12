require 'net/http'
require 'uri'
require 'json'
require 'nokogiri'
require 'csv'
require 'time'

class CarDetailsScraper
  def initialize
    @headers = {
      'User-Agent' => 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
    }
  end

  def get_car_details(url)
    begin
      uri = URI(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true if uri.scheme == 'https'
      
      request = Net::HTTP::Get.new(uri)
      @headers.each { |key, value| request[key] = value }
      
      response = http.request(request)
      
      if response.code == '200'
        doc = Nokogiri::HTML(response.body)
        car_data = create_empty_car_data(url)
        
        # Extract directly to database fields
        car_data['_temp_id'] = extract_car_id_from_url(url)
        extract_basic_info_from_meta(doc, car_data)
        extract_price(doc, car_data)
        extract_specifications(doc, car_data)
        car_data['seller_phone'] = extract_mobile_number_with_requests(car_data['_temp_id'])
        car_data['images'] = extract_pictures(doc)
        
        # Map internal fields to database schema
        map_to_database_schema(car_data)
        
        return car_data
      else
        puts "Error fetching URL #{url}: HTTP #{response.code}"
        return { 'url' => url, 'error' => "HTTP #{response.code}" }
      end
    rescue => e
      puts "Error processing car details for #{url}: #{e.message}"
      return { 'url' => url, 'error' => e.message }
    end
  end

  def create_empty_car_data(url)
    {
      # Database schema mapping
      'ad_city' => '',                    # Extract from location data
      'ad_city_area' => '',               # Extract from location data  
      'ad_description' => '',             # Not available in current extraction
      'ad_url' => url,
      'ad_dealer_name' => '',             # Not available in current extraction
      'ad_dealer_url' => '',              # Not available in current extraction
      'service_history' => '',            # Not available in current extraction
      'drive_type' => '',                 # Extract from specifications
      'regional_specs' => '',             # Maps to assembly
      'num_previous_owners' => '',        # Not available in current extraction
      'num_cylinders' => '',              # Extract from specifications
      'accident_history' => '',           # Extract from specifications
      'after_market_modifications' => '', # Not available in current extraction
      'manufacturer' => '',               # Maps to make
      'model' => '',                      # Maps to model
      'item_condition' => '',             # Not available in current extraction
      'fuel_type' => '',                  # Extract from specifications
      'main_image' => '',                 # First image from pictures array
      'transmission' => '',               # Extract from specifications
      'color' => '',                      # Extract from specifications
      'body_type' => '',                  # Extract from specifications
      'model_year' => '',                 # Maps to year
      'num_doors' => nil,                 # Extract from specifications (integer)
      'seating_capacity' => nil,          # Extract from specifications (integer)
      'interior_color' => '',             # Not available in current extraction
      'engine_type' => '',                # Not available in current extraction
      'engine_displacement' => nil,       # Maps to engine_capacity (integer)
      'mileage_type' => 'km',             # Default to km
      'mileage_value' => nil,             # Maps to mileage (integer)
      'mileage_unit' => 'km',             # Default to km
      'price' => nil,                     # Extract price (integer)
      'availability' => 'available',      # Default to available
      'price_currency' => 'AED',          # Default to AED
      'vehicle_name' => '',               # Combination of make, model, trim
      'seller_first_name' => '',          # Not available in current extraction
      'seller_last_name' => '',           # Not available in current extraction
      'seller_phone' => '',               # Maps to mobile_number
      'seller_email' => '',               # Not available in current extraction
      'market' => 0,                      # Default to 0 (UAE market)
      'vehicle_id' => '',                 # Maps to id
      'images' => [],                     # Maps to pictures (JSON array)
      'original_site' => 'yallamotor',    # Default to yallamotor
      'features' => {},                   # Empty JSON object for now
      'engine_capacity' => nil,           # Extract from specifications (integer)
      
      # Temporary fields for complex processing
      '_temp_trim_version' => '',
      '_temp_id' => 0
    }
  end

  def map_to_database_schema(car_data)
    # Set main image to first picture if available
    car_data['main_image'] = car_data['images'].first if car_data['images'] && !car_data['images'].empty?
    
    # Create vehicle name from make, model, and trim
    name_parts = [car_data['manufacturer'], car_data['model'], car_data['_temp_trim_version']].reject(&:empty?)
    car_data['vehicle_name'] = name_parts.join(' ')
    
    # Convert ID to string for vehicle_id field
    car_data['vehicle_id'] = car_data['_temp_id'].to_s
    
    # Convert year to string for model_year field
    car_data['model_year'] = car_data['model_year'].to_s if car_data['model_year']
    
    # Set timestamps
    current_time = Time.now
    car_data['created_at'] = current_time
    car_data['updated_at'] = current_time
    
    # Remove temporary fields from final output
    car_data.keys.select { |k| k.start_with?('_temp_') }.each do |key|
      car_data.delete(key)
    end
    
    car_data
  end

  def extract_car_id_from_url(url)
    match = url.match(/-(\d+)$/)
    if match
      return match[1].to_i
    end
    return 0
  end

  def extract_basic_info_from_meta(doc, car_data)
    h1 = doc.css('h1.font24').first
    if h1
      h1_text = h1.text.strip
      h1_parts = h1_text.split.reject { |w| w.downcase =~ /\A(new|old|used|car)\z/ }
      
      year = nil
      if !h1_parts.empty? && h1_parts.last.match?(/^\d{4}$/)
        year = h1_parts.last
        h1_parts = h1_parts[0..-2]
      end
      
      car_data['manufacturer'] = h1_parts[0] if h1_parts.length > 0
      car_data['model'] = h1_parts[1] if h1_parts.length > 1
      car_data['_temp_trim_version'] = h1_parts[2..-1].join(' ') if h1_parts.length > 2
      car_data['model_year'] = year.to_i if year
    end
  end

  def extract_price(doc, car_data)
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
    highlight_boxes = doc.css('div.box1')
    
    highlight_boxes.each do |box|
      label_element = box.css('div.font10.color-gray.text-center').first
      value_element = box.css('div.font14.text-center.font-b.m2t, div.font14.text-center.font-b.m2t.color-blue').first
      
      if label_element && value_element
        label = label_element.text.strip.downcase
        value = value_element.text.strip
        
        next if value.empty?
        
        if label.include?('model year') && car_data['model_year'].to_s.empty?
          car_data['model_year'] = value.to_i
        elsif label.include?('kilometers') && car_data['mileage_value'].to_s.empty?
          mileage_match = value.match(/(\d{1,3}(?:,\d{3})*)/)
          if mileage_match
            car_data['mileage_value'] = mileage_match[1].gsub(',', '').to_i
          end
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
  end

  def extract_car_details_table(doc, car_data)
    detail_rows = doc.css('div.row.is-m.is-compact')
    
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

  def extract_mobile_number_with_requests(car_id)
    begin
      api_url = "https://uae.yallamotor.com/used_cars/used_car_whatsapp_lead_recording?id=#{car_id}&lead_source=used_cars_vdp_desktop"
      puts "API call for car ID #{car_id}: #{api_url}"
      
      uri = URI(api_url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      
      request = Net::HTTP::Get.new(uri)
      @headers.each { |key, value| request[key] = value }
      
      response = http.request(request)
      
      if response.code == '200'
        data = JSON.parse(response.body)
        puts "API Response success: #{data['success']}"
        
        if data['used_car']
          used_car = data['used_car']
          
          if used_car['mobile'] && !used_car['mobile'].empty?
            phone = used_car['mobile']
            puts "Phone extracted from API mobile field: #{phone}"
            return phone
          elsif used_car['whatsapp_number'] && !used_car['whatsapp_number'].empty?
            phone = used_car['whatsapp_number']
            puts "Phone extracted from API whatsapp_number field: #{phone}"
            return phone
          elsif used_car['associated_data']
            begin
              associated_data = JSON.parse(used_car['associated_data'])
              if associated_data['en'] && associated_data['en']['user']
                user_phone = associated_data['en']['user']['phone']
                if user_phone && !user_phone.empty?
                  puts "Phone extracted from API user data: #{user_phone}"
                  return user_phone
                end
              end
            rescue JSON::ParserError
              # Ignore JSON parsing errors for associated_data
            end
          end
        end
      else
        puts "API request failed for car ID #{car_id}: HTTP #{response.code}"
      end
    rescue => e
      puts "Phone extraction failed for car ID #{car_id}: #{e.message}"
    end
    
    return ''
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

  def extract_multiple_cars(car_urls, delay = 1.5)
    results = []
    
    car_urls.each_with_index do |url, index|
      puts "Processing car #{index + 1}/#{car_urls.length}: #{url}"
      
      begin
        car_data = get_car_details(url)
        
        puts "Extracted data for #{url}:"
        car_data.each { |k, v| puts "  #{k}: #{v}" }
        puts "-" * 40
        
        results << car_data
      rescue => e
        puts "Error processing #{url}: #{e.message}"
        error_data = create_empty_car_data(url)
        error_data['error'] = e.message
        results << error_data
      end
      
      if delay > 0 && index < car_urls.length - 1
        sleep(delay)
      end
    end
    
    return results
  end

  def save_car_details_to_json(car_details, filename = nil)
    if filename.nil?
      timestamp = Time.now.strftime("%Y%m%d_%H%M%S")
      filename = "car_details_#{timestamp}.json"
    end
    
    File.open(filename, 'w') do |file|
      file.write(JSON.pretty_generate(car_details))
    end
    
    puts "Car details saved to: #{filename}"
    puts "Total records saved: #{car_details.length}"
  end
end

# Example usage
if __FILE__ == $0
  scraper = CarDetailsScraper.new
  
  input_csv = "yallamotor_cars_20250807_171922.csv"
  
  # Read CSV file
  all_urls = []
  CSV.foreach(input_csv, headers: true) do |row|
    href = row['href']
    all_urls << href if href && !href.empty?
  end
  
  base_url = "https://uae.yallamotor.com"
  car_urls = all_urls.map do |url|
    url.start_with?('http') ? url : base_url + url
  end
  
  puts "Testing Ruby scraper with API-based phone extraction..."
  puts "Found #{car_urls.length} car URLs total"
  
  # Test with just the first 3 cars for initial testing
  test_urls = car_urls.first(3)
  puts "Testing with first #{test_urls.length} cars"
  
  all_car_data = scraper.extract_multiple_cars(test_urls, 1.5)
  
  scraper.save_car_details_to_json(all_car_data)
end